import React, { useEffect, useState, useCallback } from "react";
import api, { formatApiError } from "@/lib/api";
import BackButton from "@/components/BackButton";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { Card } from "@/components/ui/card";
import { Switch } from "@/components/ui/switch";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Checkbox } from "@/components/ui/checkbox";
import { Badge } from "@/components/ui/badge";
import { toast } from "sonner";
import { Plus, Trash2, Pencil, ClipboardCheck, ClipboardList, RefreshCw, ArrowLeft, Search, X } from "lucide-react";
import RichEditor from "@/components/RichEditor";

const empty = {
  title: "", description: "", test_type: "practice", class_level: "10", subject: "maths",
  dedication_date: "",
  scheduled_date: "", start_date: "", start_time: "20:00", end_date: "", end_time: "", duration_minutes: 60,
  negative_marking: true, question_ids: [], is_published: false,
  unlock_score_required: null, prerequisite_test_id: null, premium_only: false,
};

const emptyQ = {
  subject: "maths", topic: "", question_text: "",
  q_type: "mcq",
  options: [{ label: "A", text: "" }, { label: "B", text: "" }, { label: "C", text: "" }, { label: "D", text: "" }],
  correct_index: 0,
  correct_answer_text: "",
  explanation: "",
  positive_marks: 1.0, negative_marks: 0.25,
  difficulty: "medium",
  image_url: "",
  allow_file_upload: false,
};

const registrationDefaults = (startDate) => ({
  registration_start_date: startDate,
  registration_start_time: "00:00",
  registration_end_date: startDate,
  registration_end_time: "23:59",
});

function TopicSearchFilter({ value, topics, onChange }) {
  const query = value === "all" ? "" : value;

  return (
    <div className="relative min-w-0">
      <Search className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-slate-400" />
      <Input
        value={query}
        onChange={(event) => onChange(event.target.value || "all")}
        placeholder="Search topics (e.g. ch)"
        aria-label="Search topics or chapters"
        list="test-topic-suggestions"
        autoComplete="off"
        className="w-full min-w-0 bg-white pl-9 pr-9"
      />
      {query && (
        <button
          type="button"
          aria-label="Clear topic search"
          className="absolute right-2 top-1/2 -translate-y-1/2 rounded p-1 text-slate-400 hover:bg-slate-100 hover:text-slate-700"
          onClick={() => onChange("all")}
        >
          <X className="h-4 w-4" />
        </button>
      )}
      <datalist id="test-topic-suggestions">
        {topics.map((topic) => <option key={topic} value={topic} />)}
      </datalist>
    </div>
  );
}

export default function ManageTests() {
  const [activeClass, setActiveClass] = useState(localStorage.getItem("admin_class_level") || "8");
  const [tests, setTests] = useState([]);
  const [premiumFilter, setPremiumFilter] = useState("all");
  const [selectedTests, setSelectedTests] = useState([]);
  const [step, setStep] = useState(1);

  const handleSelectClass = (cls) => {
    setActiveClass(cls);
    setStep(2);
  };
  const [questions, setQuestions] = useState([]);
  const [questionFilters, setQuestionFilters] = useState({ difficulty: "all", topic: "all", category: "all", premium: "all", createdDate: "", publishedDate: "" });
  const [open, setOpen] = useState(false);
  const [form, setForm] = useState({ ...empty, class_level: activeClass });
  const [editing, setEditing] = useState(null);

  // Inline question creator states
  const [showAddQ, setShowAddQ] = useState(false);
  const [qForm, setQForm] = useState({ ...emptyQ });
  const [draftQuestions, setDraftQuestions] = useState([]);

  // Attempts modal
  const [attemptsOpen, setAttemptsOpen] = useState(false);
  const [attemptsTest, setAttemptsTest] = useState(null);
  const [attempts, setAttempts] = useState([]);
  const [attemptsLoading, setAttemptsLoading] = useState(false);
  const [editingAttempt, setEditingAttempt] = useState(null);
  const [attemptEdit, setAttemptEdit] = useState({ score: 0, total_marks: 0, percent: 0, submitted: true });

  const [testLbStatus, setTestLbStatus] = useState({});
  const [dedicationPolls, setDedicationPolls] = useState([]);
  const [pollsLoading, setPollsLoading] = useState(false);
  const defaultContestDate = new Date(Date.now() + 86400000).toISOString().slice(0, 10);
  const [pollStart, setPollStart] = useState({ contest_start_date: defaultContestDate, contest_start_time: "09:00" });
  const [pollWindow, setPollWindow] = useState(() => registrationDefaults(new Date().toISOString().slice(0, 10)));
  const [pollPrize, setPollPrize] = useState("");
  const [pollEdit, setPollEdit] = useState(null);
  const [participantsPoll, setParticipantsPoll] = useState(null);
  const [participants, setParticipants] = useState([]);
  const [participantsLoading, setParticipantsLoading] = useState(false);
  const [participantSearch, setParticipantSearch] = useState("");
  const [studentSearch, setStudentSearch] = useState("");
  const [studentResults, setStudentResults] = useState([]);
  const [participantEdit, setParticipantEdit] = useState(null);

  const loadDedicationPolls = useCallback(async () => {
    setPollsLoading(true);
    try {
      const response = await api.get("/api/admin/consistency-league/challenges");
      setDedicationPolls(response.data.items || []);
    } catch (err) {
      toast.error(formatApiError(err));
    } finally {
      setPollsLoading(false);
    }
  }, []);

  const evaluateDedication = async () => {
    try {
      const response = await api.post("/api/admin/consistency-league/evaluate");
      toast.success(`Evaluated ${response.data.processed || 0} active participation cycle(s)`);
    } catch (err) { toast.error(formatApiError(err)); }
  };

  const createDedicationPoll = async () => {
    try {
      await api.post("/api/admin/consistency-league/challenges", {
        ...pollStart,
        ...pollWindow,
        prize: pollPrize.trim() || "Prize announced by admin",
      });
      toast.success("Next Consistency League contest created");
      loadDedicationPolls();
    } catch (err) { toast.error(formatApiError(err)); }
  };

  const savePollEdit = async () => {
    if (!pollEdit) return;
    try {
      const payload = {
        title: pollEdit.title,
        description: pollEdit.description,
        prize: pollEdit.prize,
        class_levels: pollEdit.class_levels,
        is_active: pollEdit.is_active,
      };
      // Dates are immutable once a contest is running. Do not send the
      // unchanged date inputs in that case, otherwise the API cannot tell an
      // actual date edit from a normal title/prize update.
      if (pollEdit.phase === "upcoming") {
        Object.assign(payload, {
          registration_start_date: pollEdit.registration_start_date,
          registration_start_time: pollEdit.registration_start_time || "00:00",
          registration_end_date: pollEdit.registration_end_date,
          registration_end_time: pollEdit.registration_end_time || "23:59",
          contest_start_date: pollEdit.contest_start_date,
          contest_start_time: pollEdit.contest_start_time || "00:00",
        });
      }
      await api.put(`/api/admin/consistency-league/challenges/${pollEdit._id}`, payload);
      toast.success("Challenge updated");
      setPollEdit(null);
      loadDedicationPolls();
    } catch (err) { toast.error(formatApiError(err)); }
  };

  const deletePoll = async (poll) => {
    if (!window.confirm(`Delete ${poll.title || poll.month_key} and all of its participation records?`)) return;
    try {
      await api.delete(`/api/admin/consistency-league/challenges/${poll._id}`);
      toast.success("Challenge deleted");
      if (participantsPoll?._id === poll._id) setParticipantsPoll(null);
      setDedicationPolls((items) => items.filter((item) => item._id !== poll._id));
      await loadDedicationPolls();
    } catch (err) { toast.error(formatApiError(err)); }
  };

  const closePoll = async (poll) => {
    if (!window.confirm(`Close ${poll.title || "this contest"}? Daily streak tracking will stop for its participants.`)) return;
    try {
      await api.post(`/api/admin/consistency-league/challenges/${poll._id}/close`);
      toast.success("Contest closed");
      await loadDedicationPolls();
    } catch (err) { toast.error(formatApiError(err)); }
  };

  const reopenPoll = async (poll) => {
    if (!window.confirm(`Reopen ${poll.title || "this contest"}? Active students will resume daily streak tracking.`)) return;
    try {
      await api.post(`/api/admin/consistency-league/challenges/${poll._id}/reopen`);
      toast.success("Contest reopened");
      await loadDedicationPolls();
    } catch (err) { toast.error(formatApiError(err)); }
  };

  const loadParticipants = useCallback(async (poll, search = "") => {
    if (!poll?._id) return;
    setParticipantsLoading(true);
    try {
      const response = await api.get(`/api/admin/consistency-league/challenges/${poll._id}/participants`, {
        params: search ? { search } : undefined,
      });
      setParticipants(response.data.items || []);
    } catch (err) { toast.error(formatApiError(err)); }
    finally { setParticipantsLoading(false); }
  }, []);

  const openParticipants = (poll) => {
    setParticipantsPoll(poll);
    setParticipantSearch("");
    setStudentSearch("");
    setStudentResults([]);
    loadParticipants(poll);
  };

  const searchStudents = async () => {
    try {
      const response = await api.get("/api/admin/users", {
        params: { role: "student", search: studentSearch, limit: 30 },
      });
      setStudentResults(response.data.items || []);
    } catch (err) { toast.error(formatApiError(err)); }
  };

  const addParticipant = async (student) => {
    try {
      await api.post(`/api/admin/consistency-league/challenges/${participantsPoll._id}/participants`, {
        user_id: student._id,
      });
      toast.success(`${student.name || "Student"} added`);
      loadParticipants(participantsPoll, participantSearch);
      loadDedicationPolls();
    } catch (err) { toast.error(formatApiError(err)); }
  };

  const saveParticipantEdit = async () => {
    if (!participantEdit) return;
    try {
      const response = await api.put(`/api/admin/consistency-league/participants/${participantEdit._id}`, {
        status: participantEdit.status,
        join_date: participantEdit.join_date,
        disqualification_reason: participantEdit.disqualification_reason || undefined,
      });
      toast.success("Participant updated");
      setParticipantEdit(null);
      // Replace the row immediately, then refresh the derived streak counts.
      // This keeps the edit visible even when the participants dialog remains open.
      if (response.data?._id) {
        setParticipants((items) => items.map((item) => (
          item._id === response.data._id ? { ...item, ...response.data } : item
        )));
      }
      await loadParticipants(participantsPoll, participantSearch);
      await loadDedicationPolls();
    } catch (err) { toast.error(formatApiError(err)); }
  };

  const removeParticipant = async (participant) => {
    const name = participant.student?.name || participant.student?.email || "this student";
    if (!window.confirm(`Remove ${name} from this challenge?`)) return;
    try {
      await api.delete(`/api/admin/consistency-league/participants/${participant._id}`);
      toast.success("Participant removed");
      loadParticipants(participantsPoll, participantSearch);
      loadDedicationPolls();
    } catch (err) { toast.error(formatApiError(err)); }
  };

  const load = useCallback(async () => {
    const params = {};
    if (activeClass !== "all") params.class_level = activeClass;
    if (premiumFilter !== "all") params.premium = premiumFilter;
    const t = await api.get("/api/tests", { params });
    const items = t.data.items || [];
    setTests(items);

    // Fetch release status for all tests
    const statuses = {};
    await Promise.all(
      items.map(async (ft) => {
        try {
          const res = await api.get(`/api/admin/leaderboard/test/${ft._id}/release-status`);
          statuses[ft._id] = res.data.released;
        } catch {}
      })
    );
    setTestLbStatus(statuses);
  }, [activeClass, premiumFilter]);

  const bulkTestPremium = async (premiumOnly) => {
    if (!selectedTests.length) { toast.error("Select at least one test"); return; }
    try {
      await api.post("/api/admin/content/bulk-premium", { content_type: "tests", ids: selectedTests, premium_only: premiumOnly });
      toast.success(`Selected tests marked ${premiumOnly ? "Premium" : "Free"}`);
      setSelectedTests([]); load();
    } catch (err) { toast.error(formatApiError(err)); }
  };

  const toggleTestLbRelease = async (testId) => {
    const current = !!testLbStatus[testId];
    try {
      const res = await api.post(`/api/admin/leaderboard/test/${testId}/release`, { released: !current });
      setTestLbStatus((prev) => ({ ...prev, [testId]: res.data.released }));
      toast.success(res.data.released ? "Test leaderboard released to students!" : "Test leaderboard hidden from students.");
    } catch (err) {
      toast.error(formatApiError(err));
    }
  };
  
  useEffect(() => { load(); }, [activeClass, load]);
  useEffect(() => { loadDedicationPolls(); }, [loadDedicationPolls]);

  useEffect(() => {
    (async () => {
      if (!open) return;
      const r = await api.get("/api/questions", { params: { class_level: form.class_level, limit: 500 } });
      setQuestions(r.data.items || []);
    })();
  }, [open, form.class_level]);

  const setF = (k, v) => setForm((s) => ({ ...s, [k]: v }));
  const toggleQ = (id) => {
    setForm((s) => ({ ...s, question_ids: s.question_ids.includes(id) ? s.question_ids.filter((x) => x !== id) : [...s.question_ids, id] }));
  };

  const handleAddDraftQuestion = () => {
    if (!qForm.topic.trim()) {
      toast.error("Topic is required");
      return;
    }
    if (!qForm.question_text.trim()) {
      toast.error("Question text is required");
      return;
    }
    if (qForm.q_type === "mcq") {
      const emptyOpt = qForm.options.some((o) => !o.text.trim());
      if (emptyOpt) {
        toast.error("Please fill all MCQ options");
        return;
      }
    } else {
      if (!qForm.correct_answer_text.trim()) {
        toast.error("Correct answer text is required for typed question");
        return;
      }
    }

    const draft = { ...qForm, _localId: Date.now() };
    setDraftQuestions((prev) => [...prev, draft]);
    toast.success("Question added to drafts");
    setQForm({ ...emptyQ });
  };

  const handleRemoveDraftQuestion = (localId) => {
    setDraftQuestions((prev) => prev.filter((d) => d._localId !== localId));
    toast.success("Draft question removed");
  };

  const handleSubmitDrafts = async () => {
    if (draftQuestions.length === 0) return;
    try {
      const createdIds = [];
      const newQuestions = [];
      for (const q of draftQuestions) {
        const payload = { ...q, class_level: form.class_level };
        if (q.q_type === "typed") payload.options = null;
        delete payload._localId;
        
        const r = await api.post("/api/questions", payload);
        createdIds.push(r.data._id);
        newQuestions.push(r.data);
      }
      toast.success(`Successfully saved ${draftQuestions.length} new question(s)`);
      setQuestions((prev) => [...newQuestions, ...prev]);
      setForm((s) => ({ ...s, question_ids: [...s.question_ids, ...createdIds] }));
      setDraftQuestions([]);
      setShowAddQ(false);
    } catch (err) {
      toast.error(formatApiError(err));
    }
  };

  const handleDeleteQuestion = async (id) => {
    if (!window.confirm("Are you sure you want to delete this question from the question bank? This action cannot be undone.")) return;
    try {
      await api.delete(`/api/questions/${id}`);
      toast.success("Question deleted");
      setQuestions((prev) => prev.filter((q) => q._id !== id));
      setForm((s) => ({ ...s, question_ids: s.question_ids.filter((qid) => qid !== id) }));
    } catch (err) {
      toast.error(formatApiError(err));
    }
  };

  const openNew = () => { setForm({ ...empty, class_level: activeClass === "all" ? "10" : activeClass }); setEditing(null); setShowAddQ(false); setQForm({ ...emptyQ }); setDraftQuestions([]); setOpen(true); };
  const openEdit = (t) => {
    setForm({
      ...empty,
      ...t,
      test_type: ["mock", "dedication"].includes(t.test_type) ? "practice" : t.test_type,
      start_date: t.start_date || t.scheduled_date || "",
      end_date: t.end_date || "",
      end_time: t.end_time || "",
      question_ids: [...(t.question_ids || [])],
    });
    setEditing(t._id); setShowAddQ(false); setQForm({ ...emptyQ }); setDraftQuestions([]); setOpen(true);
  };

  const save = async () => {
    try {
      const payload = { ...form };
      if (!payload.title.trim()) { toast.error("Test title is required"); return; }
      if (payload.test_type === "final") {
        payload.scheduled_date = payload.start_date;
        if (!payload.start_date || !payload.start_time) { toast.error("Final tests require a start date and time"); return; }
        const start = new Date(`${payload.start_date}T${payload.start_time}:00+05:30`);
        if (!editing && start < new Date()) { toast.error("Start date and time cannot be in the past"); return; }
        if (payload.end_time && new Date(`${payload.end_date || payload.start_date}T${payload.end_time}:00+05:30`) <= start) { toast.error("End date and time must be after the start"); return; }
      } else {
        payload.scheduled_date = payload.start_date;
        if (!payload.start_date || !payload.start_time) { toast.error("Practice tests require a start date and time"); return; }
        const start = new Date(`${payload.start_date}T${payload.start_time}:00+05:30`);
        if (!editing && start < new Date()) { toast.error("Start date and time cannot be in the past"); return; }
        if (payload.end_time && new Date(`${payload.end_date || payload.start_date}T${payload.end_time}:00+05:30`) <= start) { toast.error("End date and time must be after the start"); return; }
        payload.test_type = "practice";
        delete payload.dedication_date;
      }
      if (!payload.duration_minutes || payload.duration_minutes < 1) { toast.error("Duration must be at least one minute"); return; }
      if (payload.unlock_score_required === "" || payload.unlock_score_required === null) payload.unlock_score_required = null;
      if (payload.prerequisite_test_id === "" || payload.prerequisite_test_id === "none") payload.prerequisite_test_id = null;
      if (editing) await api.put(`/api/tests/${editing}`, payload);
      else await api.post("/api/tests", payload);
      toast.success("Saved"); setOpen(false); load();
    } catch (err) { toast.error(formatApiError(err)); }
  };

  const del = async (id) => {
    if (!window.confirm("Delete test?")) return;
    await api.delete(`/api/tests/${id}`); toast.success("Deleted"); load();
  };

  const togglePublish = async (t) => {
    await api.put(`/api/tests/${t._id}`, { is_published: !t.is_published });
    load();
  };

  const openAttempts = async (t) => {
    setAttemptsTest(t);
    setAttemptsOpen(true);
    setAttemptsLoading(true);
    try {
      const r = await api.get(`/api/tests/${t._id}/attempts`);
      setAttempts(r.data.items || []);
    } catch (err) {
      toast.error(formatApiError(err));
    } finally {
      setAttemptsLoading(false);
    }
  };

  const beginAttemptEdit = (attempt) => {
    setEditingAttempt(attempt._id);
    setAttemptEdit({
      score: attempt.score ?? 0,
      total_marks: attempt.total_marks ?? 0,
      percent: attempt.percent ?? 0,
      submitted: !!attempt.submitted_at,
    });
  };

  const saveAttemptEdit = async () => {
    try {
      await api.put(`/api/admin/leaderboard/attempt/${editingAttempt}`, attemptEdit);
      toast.success("Leaderboard result corrected and ranks recalculated");
      setEditingAttempt(null);
      if (attemptsTest) await openAttempts(attemptsTest);
    } catch (err) { toast.error(formatApiError(err)); }
  };

  const today = new Date().toISOString().slice(0, 10);
  const topics = [...new Set(questions.map((q) => q.topic).filter(Boolean))].sort((a, b) =>
    a.localeCompare(b, undefined, { numeric: true, sensitivity: "base" })
  );
  const topicQuery = questionFilters.topic === "all" ? "" : questionFilters.topic.trim().toLowerCase();
  const visibleQuestions = questions.filter((q) => {
    const category = q.category || (q.is_published === false ? "draft" : "question_bank");
    const created = (q.created_at || "").slice(0, 10);
    const published = (q.published_at || "").slice(0, 10);
    return (questionFilters.difficulty === "all" || q.difficulty === questionFilters.difficulty)
      && (!topicQuery || (q.topic || "").toLowerCase().includes(topicQuery))
      && (questionFilters.category === "all" || category === questionFilters.category)
      && (questionFilters.premium === "all" || (questionFilters.premium === "premium") === !!q.premium_only)
      && (!questionFilters.createdDate || created === questionFilters.createdDate)
      && (!questionFilters.publishedDate || published === questionFilters.publishedDate);
  });
  const questionSections = ["easy", "medium", "hard"].map((difficulty) => ({
    difficulty,
    items: visibleQuestions.filter((q) => (q.difficulty || "medium") === difficulty),
    selected: questions.filter((q) => (q.difficulty || "medium") === difficulty && form.question_ids.includes(q._id)).length,
  }));

  const classesList = [
    { id: "all", label: "All Classes", desc: "View and manage tests across all grade levels", tone: "bg-purple-50 text-[#7C3AED] border-purple-200" },
    { id: "8", label: "Class 8", desc: "Grade 8 Consistency League & Final Tests", tone: "bg-blue-50 text-[#2563EB] border-blue-200" },
    { id: "9", label: "Class 9", desc: "Grade 9 Consistency League & Final Tests", tone: "bg-emerald-50 text-emerald-700 border-emerald-200" },
    { id: "10", label: "Class 10", desc: "Grade 10 Consistency League & Final Tests", tone: "bg-amber-50 text-amber-700 border-amber-200" },
  ];

  return (
    <div className="max-w-7xl mx-auto px-6 sm:px-10 py-10">
      <div className="flex items-center justify-between gap-4 mb-6">
        <BackButton to="/admin" label="Admin dashboard" />
        {step === 2 && (
          <Button
            onClick={() => setStep(1)}
            variant="outline"
            className="rounded-full border-[#7C3AED]/30 bg-purple-50/60 hover:bg-purple-100/80 text-[#7C3AED] font-semibold text-sm h-10 px-5 shadow-sm transition-all flex items-center gap-2"
          >
            <ArrowLeft size={16} />
            <span>Change Class ({activeClass === "all" ? "All Classes" : `Class ${activeClass}`})</span>
          </Button>
        )}
      </div>

      {step === 1 ? (
        <div>
          <div className="text-xs tracking-[0.24em] uppercase text-[#7C3AED] font-semibold">Step 1 of 2</div>
          <h1 className="mt-2 font-serif text-4xl text-[#0F1B4C] font-semibold">Manage Tests — Select Class</h1>
          <p className="mt-1 text-[#64748B] text-sm">Choose a class level to schedule tests or release test leaderboards.</p>

          <div className="mt-8 grid sm:grid-cols-2 gap-5">
            {classesList.map((c) => (
              <Card
                key={c.id}
                onClick={() => handleSelectClass(c.id)}
                className="p-6 rounded-3xl border-slate-200 hover:border-[#7C3AED] hover:shadow-xl transition-all cursor-pointer bg-white group flex flex-col justify-between"
              >
                <div className="flex items-start justify-between">
                  <div className={`w-12 h-12 rounded-2xl grid place-items-center border ${c.tone}`}>
                    <ClipboardList size={24} />
                  </div>
                  {activeClass === c.id && (
                    <Badge className="bg-[#7C3AED] text-white text-[10px]">Selected</Badge>
                  )}
                </div>

                <div className="mt-6">
                  <h3 className="font-serif text-2xl text-[#0F1B4C] font-semibold group-hover:text-[#7C3AED] transition-colors">{c.label}</h3>
                  <p className="text-xs text-[#64748B] mt-1 leading-relaxed">{c.desc}</p>
                </div>

                <div className="mt-6 pt-4 border-t border-slate-100 flex items-center justify-between text-xs font-semibold text-[#7C3AED]">
                  <span>Manage Class Tests</span>
                  <Plus size={16} className="group-hover:translate-x-1 transition-transform" />
                </div>
              </Card>
            ))}
          </div>
        </div>
      ) : (
        <div>
          <div className="flex items-start justify-between gap-4 flex-wrap">
            <div>
              <div className="text-xs tracking-[0.24em] uppercase text-[#7C3AED] font-semibold">Manage Tests</div>
              <h1 className="mt-2 font-serif text-4xl text-[#0F1B4C] font-semibold">
                {activeClass === "all" ? "All Tests" : `Class ${activeClass} Tests`}
              </h1>
            </div>
            <Dialog open={open} onOpenChange={setOpen}>
              <DialogTrigger asChild>
                <Button onClick={openNew} data-testid="admin-add-test-btn" className="rounded-full bg-[#7C3AED] hover:bg-[#6D28D9]"><Plus size={16} className="mr-1" /> New test</Button>
              </DialogTrigger>
          <DialogContent className="w-[calc(100vw-2rem)] max-w-[calc(100vw-2rem)] sm:max-w-4xl max-h-[calc(100vh-2rem)] overflow-y-auto overflow-x-hidden p-4 sm:p-6">
            <DialogHeader className="pr-8">
              <DialogTitle className="font-serif">
                {showAddQ ? "Add questions to test" : editing ? "Edit test" : "Create test"}
              </DialogTitle>
            </DialogHeader>
            <div className="min-w-0 space-y-4">
              {!showAddQ && (
                <>
                  <div className="grid min-w-0 grid-cols-1 gap-3 sm:grid-cols-2">
                    <div className="min-w-0"><Label>Title</Label><Input data-testid="test-title-input" value={form.title} onChange={(e) => setF("title", e.target.value)} className="mt-1 w-full min-w-0" /></div>
                    <div className="min-w-0"><Label>Type</Label>
                      <Select value={form.test_type} onValueChange={(v) => setF("test_type", v)}>
                        <SelectTrigger className="mt-1 w-full min-w-0"><SelectValue /></SelectTrigger>
                        <SelectContent><SelectItem value="practice">Practice Test</SelectItem><SelectItem value="final">Final</SelectItem></SelectContent>
                      </Select>
                    </div>
                  </div>
                  <div><Label>Description</Label><Textarea rows={2} value={form.description} onChange={(e) => setF("description", e.target.value)} /></div>
                  <div className="grid min-w-0 grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-5">
                    <div className="min-w-0"><Label>Class</Label><Select value={form.class_level} onValueChange={(v) => setF("class_level", v)}><SelectTrigger className="mt-1 w-full min-w-0"><SelectValue /></SelectTrigger><SelectContent>{["8","9","10"].map((c) => <SelectItem key={c} value={c}>{c}</SelectItem>)}</SelectContent></Select></div>
                    <>
                      <div className="min-w-0"><Label>Start date</Label><Input type="date" min={editing ? undefined : today} data-testid="test-date-input" value={form.start_date || ""} onChange={(e) => setF("start_date", e.target.value)} className="mt-1 w-full min-w-0" /></div>
                      <div className="min-w-0"><Label>Start time (IST)</Label><Input type="time" value={form.start_time || ""} onChange={(e) => setF("start_time", e.target.value)} className="mt-1 w-full min-w-0" /></div>
                      <div className="min-w-0"><Label>End date (optional)</Label><Input type="date" min={form.start_date || today} value={form.end_date || ""} onChange={(e) => setF("end_date", e.target.value)} className="mt-1 w-full min-w-0" /></div>
                      <div className="min-w-0"><Label>End time (optional, IST)</Label><Input type="time" value={form.end_time || ""} onChange={(e) => setF("end_time", e.target.value)} className="mt-1 w-full min-w-0" /></div>
                    </>
                  </div>
                  <p className="text-xs text-[#64748B]">End date/time is optional; when omitted, the test ends after its duration. A submitted daily test counts as contest attendance for joined students.</p>
                  <div className="grid min-w-0 grid-cols-1 gap-3 sm:grid-cols-3">
                    <div className="min-w-0"><Label>Duration (min)</Label><Input type="number" value={form.duration_minutes} onChange={(e) => setF("duration_minutes", parseInt(e.target.value))} className="mt-1 w-full min-w-0" /></div>
                    <div className="flex min-w-0 items-center gap-2 sm:items-end sm:pb-3"><Switch className="shrink-0" checked={form.negative_marking} onCheckedChange={(v) => setF("negative_marking", v)} id="neg" /><Label className="leading-tight" htmlFor="neg">Negative marking</Label></div>
                    <div className="flex min-w-0 items-center gap-2 sm:items-end sm:pb-3"><Switch className="shrink-0" checked={form.premium_only} onCheckedChange={(v) => setF("premium_only", v)} id="prem" /><Label className="leading-tight" htmlFor="prem">Premium only</Label></div>
                  </div>

                  {form.test_type === "final" && (
                    <div className="grid min-w-0 grid-cols-1 gap-3 rounded-lg bg-[#7C3AED]/5 border border-[#7C3AED]/20 p-4 sm:grid-cols-2">
                      <div className="min-w-0">
                        <Label>Prerequisite test</Label>
                        <Select value={form.prerequisite_test_id || "none"} onValueChange={(v) => setF("prerequisite_test_id", v === "none" ? null : v)}>
                          <SelectTrigger className="mt-1 w-full min-w-0"><SelectValue placeholder="None" /></SelectTrigger>
                          <SelectContent>
                            <SelectItem value="none">None</SelectItem>
                            {tests.filter((t) => ["mock", "dedication", "practice"].includes(t.test_type) && t._id && t._id !== editing && t._id !== "").map((t) => (
                              <SelectItem key={t._id} value={t._id}>{t.title}</SelectItem>
                            ))}
                          </SelectContent>
                        </Select>
                      </div>
                      <div className="min-w-0">
                        <Label>Unlock score % (e.g. 50)</Label>
                        <Input type="number" value={form.unlock_score_required ?? ""} onChange={(e) => setF("unlock_score_required", e.target.value === "" ? null : parseFloat(e.target.value))} className="mt-1" />
                      </div>
                    </div>
                  )}
                </>
              )}

              <div>
                <div className="flex flex-col gap-2 sm:flex-row sm:items-center sm:justify-between">
                  <Label>Questions ({form.question_ids.length} selected)</Label>
                  <Button
                    type="button"
                    variant="link"
                    size="sm"
                    className="h-auto self-start p-0 text-[#7C3AED] hover:text-[#6D28D9] font-medium sm:self-auto"
                    onClick={() => {
                      setQForm({ ...emptyQ });
                      setShowAddQ(!showAddQ);
                    }}
                  >
                    {showAddQ ? "Cancel new question" : "+ Create new question"}
                  </Button>
                </div>

                {showAddQ && (
                  <div className="mt-3 p-4 rounded-xl border border-[#7C3AED]/20 bg-[#7C3AED]/5 space-y-3">
                    <div className="text-xs font-semibold uppercase tracking-wider text-[#7C3AED]">Create inline question</div>
                    
                    <div className="grid min-w-0 grid-cols-1 gap-3 sm:grid-cols-2">
                      <div className="min-w-0">
                        <Label>Topic</Label>
                        <Input
                          className="mt-1 bg-white"
                          value={qForm.topic}
                          onChange={(e) => setQForm((s) => ({ ...s, topic: e.target.value }))}
                          placeholder="Algebra"
                        />
                      </div>
                      <div className="min-w-0">
                        <Label>Type</Label>
                        <Select
                          value={qForm.q_type}
                          onValueChange={(v) => setQForm((s) => ({ ...s, q_type: v }))}
                        >
                          <SelectTrigger className="mt-1 bg-white"><SelectValue /></SelectTrigger>
                          <SelectContent>
                            <SelectItem value="mcq">MCQ</SelectItem>
                            <SelectItem value="typed">Typed</SelectItem>
                            <SelectItem value="file_upload">File / Image Upload</SelectItem>
                          </SelectContent>
                        </Select>
                      </div>
                    </div>

                    <div>
                      <Label>Question Text</Label>
                      <div className="mt-1 bg-white border rounded-md overflow-hidden">
                        <RichEditor
                          value={qForm.question_text}
                          onChange={(html) => setQForm((s) => ({ ...s, question_text: html }))}
                          placeholder="Type or paste the question text..."
                        />
                      </div>
                    </div>

                    {qForm.q_type === "mcq" ? (
                      <div>
                        <Label>Options</Label>
                        <div className="mt-1 space-y-2">
                          {qForm.options.map((o, idx) => (
                            <div key={idx} className="flex min-w-0 items-center gap-2">
                              <input
                                type="radio"
                                name="inline_correct_index"
                                checked={qForm.correct_index === idx}
                                onChange={() => setQForm((s) => ({ ...s, correct_index: idx }))}
                                className="w-4 h-4 accent-[#7C3AED]"
                              />
                              <span className="font-mono text-xs text-[#7C3AED] w-4">{o.label}</span>
                              <Input
                                className="min-w-0 flex-1 bg-white"
                                value={o.text}
                                onChange={(e) => {
                                  const newOpts = [...qForm.options];
                                  newOpts[idx] = { ...newOpts[idx], text: e.target.value };
                                  setQForm((s) => ({ ...s, options: newOpts }));
                                }}
                                placeholder={`Option ${o.label}`}
                              />
                            </div>
                          ))}
                        </div>
                      </div>
                    ) : qForm.q_type === "typed" ? (
                      <div>
                        <Label>Correct typed answer</Label>
                        <Input
                          className="mt-1 font-mono bg-white"
                          value={qForm.correct_answer_text}
                          onChange={(e) => setQForm((s) => ({ ...s, correct_answer_text: e.target.value }))}
                          placeholder="Correct answer text"
                        />
                      </div>
                    ) : (
                      <div className="p-3 bg-purple-50/60 rounded-xl border border-purple-200 text-xs text-[#7C3AED] font-semibold">
                        📁 Students will be prompted to upload an image or PDF solution file (.pdf, .jpg, .jpeg, .png).
                      </div>
                    )}

                    <div className="flex min-w-0 items-start gap-2 p-3 bg-purple-50/60 rounded-xl border border-purple-200">
                      <input
                        type="checkbox"
                        id="inline_allow_file_upload_cb"
                        checked={qForm.allow_file_upload || false}
                        onChange={(e) => setQForm((s) => ({ ...s, allow_file_upload: e.target.checked }))}
                        className="w-4 h-4 accent-[#7C3AED] rounded"
                      />
                      <Label htmlFor="inline_allow_file_upload_cb" className="min-w-0 cursor-pointer text-xs font-semibold leading-relaxed text-[#0F1B4C]">
                        Enable optional file / image solution upload for student (.pdf, .jpg, .jpeg, .png)
                      </Label>
                    </div>

                    <div>
                      <Label>Explanation</Label>
                      <Textarea
                        className="bg-white mt-1"
                        rows={2}
                        value={qForm.explanation}
                        onChange={(e) => setQForm((s) => ({ ...s, explanation: e.target.value }))}
                        placeholder="Explanation of the correct answer..."
                      />
                    </div>

                    <div className="grid min-w-0 grid-cols-1 gap-3 sm:grid-cols-3">
                      <div className="min-w-0">
                        <Label>+ marks</Label>
                        <Input
                          className="bg-white mt-1"
                          type="number"
                          step="0.25"
                          value={qForm.positive_marks}
                          onChange={(e) => setQForm((s) => ({ ...s, positive_marks: parseFloat(e.target.value) }))}
                        />
                      </div>
                      <div className="min-w-0">
                        <Label>− marks</Label>
                        <Input
                          className="bg-white mt-1"
                          type="number"
                          step="0.25"
                          value={qForm.negative_marks}
                          onChange={(e) => setQForm((s) => ({ ...s, negative_marks: parseFloat(e.target.value) }))}
                        />
                      </div>
                      <div className="min-w-0">
                        <Label>Difficulty</Label>
                        <Select
                          value={qForm.difficulty}
                          onValueChange={(v) => setQForm((s) => ({ ...s, difficulty: v }))}
                        >
                          <SelectTrigger className="bg-white mt-1"><SelectValue /></SelectTrigger>
                          <SelectContent>
                            <SelectItem value="easy">Easy</SelectItem>
                            <SelectItem value="medium">Medium</SelectItem>
                            <SelectItem value="hard">Hard</SelectItem>
                          </SelectContent>
                        </Select>
                      </div>
                    </div>

                    <div className="flex justify-end gap-2 pt-2">
                      <Button
                        type="button"
                        variant="outline"
                        size="sm"
                        onClick={() => setShowAddQ(false)}
                      >
                        Cancel
                      </Button>
                      <Button
                        type="button"
                        size="sm"
                        className="bg-[#7C3AED] hover:bg-[#6D28D9] text-white rounded-full"
                        onClick={handleAddDraftQuestion}
                      >
                        Add to Drafts
                      </Button>
                    </div>
                  </div>
                )}

                {draftQuestions.length > 0 && (
                  <div className="mt-3 p-4 rounded-xl border border-slate-200 bg-slate-50 space-y-3">
                    <div className="flex flex-col gap-2 sm:flex-row sm:items-center sm:justify-between">
                      <div className="text-xs font-semibold uppercase tracking-wider text-slate-500 font-medium">Draft Questions ({draftQuestions.length})</div>
                      <div className="flex flex-wrap gap-2">
                        <Button
                          type="button"
                          variant="outline"
                          size="sm"
                          className="rounded-full h-8 px-4"
                          onClick={() => setShowAddQ(false)}
                        >
                          Back to test details
                        </Button>
                        <Button
                          type="button"
                          size="sm"
                          className="bg-[#0F1B4C] hover:bg-[#2563EB] text-white rounded-full h-8 px-4"
                          onClick={handleSubmitDrafts}
                        >
                          Save & Add All Drafts
                        </Button>
                      </div>
                    </div>
                    <div className="space-y-2 max-h-40 overflow-y-auto divide-y divide-slate-100">
                      {draftQuestions.map((dq) => (
                        <div key={dq._localId} className="flex items-start justify-between gap-4 py-2 first:pt-0 last:pb-0">
                          <div className="text-sm min-w-0 flex-1">
                            <span className="text-xs text-[#7C3AED] font-semibold uppercase tracking-wider mr-2">{dq.topic || "No Topic"}</span>
                            <span className="text-[10px] bg-slate-200 text-slate-700 px-2 py-0.5 rounded font-mono uppercase font-bold">{dq.q_type}</span>
                            <div className="text-[#0F1B4C] mt-1 line-clamp-1 text-xs" dangerouslySetInnerHTML={{ __html: dq.question_text }} />
                          </div>
                          <Button
                            type="button"
                            variant="ghost"
                            size="icon"
                            className="h-8 w-8 text-red-500 hover:bg-red-50 shrink-0"
                            onClick={() => handleRemoveDraftQuestion(dq._localId)}
                          >
                            <Trash2 size={14} />
                          </Button>
                        </div>
                      ))}
                    </div>
                  </div>
                )}

                {!showAddQ && (
                  <div className="mt-3 space-y-3">
                    <div className="grid min-w-0 grid-cols-1 gap-2 rounded-xl bg-slate-50 border border-slate-200 p-3 sm:grid-cols-2 lg:grid-cols-3 [&>*]:min-w-0">
                      <Select value={questionFilters.difficulty} onValueChange={(v) => setQuestionFilters((f) => ({ ...f, difficulty: v }))}><SelectTrigger className="w-full min-w-0"><SelectValue placeholder="Difficulty" /></SelectTrigger><SelectContent><SelectItem value="all">All difficulties</SelectItem><SelectItem value="easy">Easy</SelectItem><SelectItem value="medium">Medium</SelectItem><SelectItem value="hard">Hard</SelectItem></SelectContent></Select>
                      <TopicSearchFilter
                        value={questionFilters.topic}
                        topics={topics}
                        onChange={(topic) => setQuestionFilters((filters) => ({ ...filters, topic }))}
                      />
                      <Select value={questionFilters.category} onValueChange={(v) => setQuestionFilters((f) => ({ ...f, category: v }))}><SelectTrigger className="w-full min-w-0"><SelectValue placeholder="Destination" /></SelectTrigger><SelectContent><SelectItem value="all">All destinations</SelectItem><SelectItem value="question_bank">Question Bank</SelectItem><SelectItem value="daily_24h">Daily 24h</SelectItem><SelectItem value="draft">Drafts</SelectItem></SelectContent></Select>
                      <Select value={questionFilters.premium} onValueChange={(v) => setQuestionFilters((f) => ({ ...f, premium: v }))}><SelectTrigger className="w-full min-w-0"><SelectValue placeholder="Access" /></SelectTrigger><SelectContent><SelectItem value="all">All access</SelectItem><SelectItem value="free">Free</SelectItem><SelectItem value="premium">Premium</SelectItem></SelectContent></Select>
                      <Input className="w-full min-w-0" type="date" title="Created date" value={questionFilters.createdDate} onChange={(e) => setQuestionFilters((f) => ({ ...f, createdDate: e.target.value }))} />
                      <Input className="w-full min-w-0" type="date" title="Published date" value={questionFilters.publishedDate} onChange={(e) => setQuestionFilters((f) => ({ ...f, publishedDate: e.target.value }))} />
                    </div>
                    <div className="flex flex-wrap gap-2 text-xs">
                      {questionSections.map((s) => <Badge key={s.difficulty} variant="outline" className="capitalize">{s.difficulty}: {s.selected} selected</Badge>)}
                    </div>
                    <div className="max-h-80 overflow-y-auto border border-slate-200 rounded-lg">
                      {questionSections.map((section) => (
                        <div key={section.difficulty}>
                          <div className="sticky top-0 z-10 px-3 py-2 bg-slate-100 border-y border-slate-200 text-xs font-bold uppercase tracking-wider text-[#0F1B4C]">{section.difficulty} questions ({section.items.length}) · {section.selected} selected</div>
                          {section.items.map((q) => (
                            <div key={q._id} className="flex items-center justify-between gap-4 p-3 hover:bg-slate-50 border-b border-slate-100" data-testid={`test-pick-q-${q._id}`}>
                              <label className="flex items-start gap-3 cursor-pointer flex-1 min-w-0">
                                <Checkbox checked={form.question_ids.includes(q._id)} onCheckedChange={() => toggleQ(q._id)} />
                                <div className="flex-1 text-sm min-w-0">
                                  <div className="flex gap-2 items-center text-xs text-[#7C3AED] uppercase tracking-widest font-semibold"><span>{q.topic || "(No topic)"}</span><Badge className={q.premium_only ? "bg-amber-500" : "bg-emerald-600"}>{q.premium_only ? "Premium" : "Free"}</Badge></div>
                                  <div className="text-[#0F1B4C] text-xs truncate" dangerouslySetInnerHTML={{ __html: q.question_text || "(Empty question text)" }} />
                                </div>
                              </label>
                              <Button type="button" variant="ghost" size="icon" className="h-8 w-8 text-red-500 hover:bg-red-50 shrink-0" onClick={(e) => { e.preventDefault(); e.stopPropagation(); handleDeleteQuestion(q._id); }}><Trash2 size={14} /></Button>
                            </div>
                          ))}
                        </div>
                      ))}
                      {visibleQuestions.length === 0 && <div className="p-4 text-sm text-[#64748B]">No questions match these filters.</div>}
                    </div>
                  </div>
                )}
              </div>

              {!showAddQ && (
                <div className="sticky bottom-0 z-20 -mx-4 flex flex-col gap-3 border-t bg-white/95 px-4 py-3 backdrop-blur sm:-mx-6 sm:flex-row sm:items-center sm:justify-between sm:px-6">
                  <div className="flex items-center gap-2"><Switch checked={form.is_published} onCheckedChange={(v) => setF("is_published", v)} id="pub" /><Label htmlFor="pub">Publish immediately</Label></div>
                  <div className="flex flex-wrap justify-end gap-2">
                    <Button variant="outline" className="rounded-full" onClick={() => setOpen(false)}>Cancel</Button>
                    <Button className="rounded-full bg-[#0F1B4C] hover:bg-[#2563EB]" onClick={save} data-testid="test-save-btn">{editing ? "Update" : "Create"}</Button>
                  </div>
                </div>
              )}
            </div>
          </DialogContent>
        </Dialog>
      </div>

      <Card className="mt-6 rounded-2xl border-purple-200 bg-gradient-to-r from-amber-50 via-purple-50 to-blue-50 p-5">
        <div className="flex flex-wrap items-center justify-between gap-4">
          <div>
            <div className="text-xs font-semibold uppercase tracking-[0.2em] text-[#7C3AED]">Daily streak contest</div>
            <h2 className="mt-1 font-serif text-2xl font-semibold text-[#0F1B4C]">Consistency League</h2>
            <p className="mt-1 text-sm text-[#64748B]">Manage challenges, participants, attendance, streaks and completion.</p>
          </div>
          <div className="flex flex-wrap items-end gap-2">
            <div><Label className="text-xs">Contest starts</Label><div className="mt-1 flex gap-1"><Input aria-label="Contest start date" type="date" value={pollStart.contest_start_date} onChange={(event) => setPollStart((value) => ({ ...value, contest_start_date: event.target.value }))} className="w-36 bg-white" /><Input aria-label="Contest start time" type="time" value={pollStart.contest_start_time} onChange={(event) => setPollStart((value) => ({ ...value, contest_start_time: event.target.value }))} className="w-28 bg-white" /></div></div>
            <div><Label className="text-xs">Registration starts</Label><div className="mt-1 flex gap-1"><Input aria-label="Registration start date" type="date" value={pollWindow.registration_start_date} onChange={(event) => setPollWindow((value) => ({ ...value, registration_start_date: event.target.value }))} className="w-36 bg-white" /><Input aria-label="Registration start time" type="time" value={pollWindow.registration_start_time} onChange={(event) => setPollWindow((value) => ({ ...value, registration_start_time: event.target.value }))} className="w-28 bg-white" /></div></div>
            <div><Label className="text-xs">Registration ends</Label><div className="mt-1 flex gap-1"><Input aria-label="Registration end date" type="date" value={pollWindow.registration_end_date} onChange={(event) => setPollWindow((value) => ({ ...value, registration_end_date: event.target.value }))} className="w-36 bg-white" /><Input aria-label="Registration end time" type="time" value={pollWindow.registration_end_time} onChange={(event) => setPollWindow((value) => ({ ...value, registration_end_time: event.target.value }))} className="w-28 bg-white" /></div></div>
            <div><Label className="text-xs">Prize</Label><Input aria-label="Contest prize" value={pollPrize} onChange={(event) => setPollPrize(event.target.value)} placeholder="e.g. Trophy + certificate" className="mt-1 w-48 bg-white" /></div>
            <Button variant="outline" className="rounded-full" onClick={createDedicationPoll}>Create next contest</Button>
            <Button variant="outline" className="rounded-full" onClick={evaluateDedication}>Evaluate now</Button>
          </div>
        </div>
        <div className="mt-3 text-xs text-[#64748B]">
          {pollsLoading ? "Loading contests…" : dedicationPolls[0] ? `${dedicationPolls[0].phase || "running"} · ${dedicationPolls[0].contest_start_date ? `starts ${dedicationPolls[0].contest_start_date} ${dedicationPolls[0].contest_start_time || "00:00"} IST` : "legacy ongoing contest"} · registration ${dedicationPolls[0].registration_start_date} ${dedicationPolls[0].registration_start_time || "00:00"} to ${dedicationPolls[0].registration_end_date} ${dedicationPolls[0].registration_end_time || "23:59"} IST` : "No contest found."}
        </div>
        {dedicationPolls.length > 0 && (
          <div className="mt-4 grid gap-3 lg:grid-cols-2">
            {dedicationPolls.slice(0, 6).map((poll) => (
              <div key={poll._id} className="rounded-xl border border-purple-100 bg-white p-4 shadow-sm">
                <div className="flex items-start justify-between gap-3">
                  <div><div className="font-semibold text-[#0F1B4C]">{poll.title || "Consistency League"}</div><div className="mt-1 text-xs text-[#64748B]">{poll.contest_start_date ? `Starts ${poll.contest_start_date} ${poll.contest_start_time || "00:00"} IST` : "Ongoing legacy contest"} · Classes {(poll.class_levels || []).join(", ")}</div></div>
                  <Badge className={poll.phase === "running" ? "bg-emerald-600" : poll.phase === "completed" ? "bg-violet-600" : "bg-amber-500"}>{(poll.phase || "upcoming").toUpperCase()}</Badge>
                </div>
                <p className="mt-2 line-clamp-2 text-xs text-[#64748B]">{poll.description}</p>
                <p className="mt-1 text-xs font-medium text-violet-700">Prize: {poll.prize || "Prize announced by admin"}</p>
                <div className="mt-3 grid grid-cols-4 gap-2 text-center text-xs">
                  <div className="rounded-lg bg-slate-50 p-2"><div className="font-bold text-[#0F1B4C]">{poll.participant_counts?.total || 0}</div><div className="text-[#64748B]">Total</div></div>
                  <div className="rounded-lg bg-blue-50 p-2"><div className="font-bold text-blue-700">{poll.participant_counts?.active || 0}</div><div className="text-[#64748B]">Active</div></div>
                  <div className="rounded-lg bg-emerald-50 p-2"><div className="font-bold text-emerald-700">{poll.participant_counts?.maintaining_percentage || 0}%</div><div className="text-[#64748B]">Maintaining</div></div>
                  <div className="rounded-lg bg-amber-50 p-2"><div className="font-bold text-amber-700">{poll.participant_counts?.streak_broken || 0}</div><div className="text-[#64748B]">Broken</div></div>
                </div>
                <div className="mt-3 flex flex-wrap gap-2">
                  <Button size="sm" variant="outline" className="rounded-full" onClick={() => openParticipants(poll)}>Participants</Button>
                  <Button size="sm" variant="outline" className="rounded-full" onClick={() => setPollEdit({ ...poll, class_levels: [...(poll.class_levels || [])] })}><Pencil size={13} className="mr-1" /> Edit</Button>
                  {poll.phase === "running" && <Button size="sm" className="rounded-full bg-violet-600 hover:bg-violet-700" onClick={() => closePoll(poll)}>Close Contest</Button>}
                  {poll.phase === "completed" && <Button size="sm" variant="outline" className="rounded-full border-violet-300 text-violet-700" onClick={() => reopenPoll(poll)}><RefreshCw size={13} className="mr-1" /> Reopen Contest</Button>}
                  <Button size="sm" variant="ghost" className="rounded-full text-red-600" onClick={() => deletePoll(poll)}><Trash2 size={13} className="mr-1" /> Delete</Button>
                </div>
              </div>
            ))}
          </div>
        )}
      </Card>

      <Dialog open={!!pollEdit} onOpenChange={(value) => { if (!value) setPollEdit(null); }}>
        <DialogContent className="max-w-xl">
          <DialogHeader><DialogTitle className="font-serif">Edit Consistency League</DialogTitle></DialogHeader>
          {pollEdit && <div className="space-y-4">
            <div><Label>Challenge title</Label><Input className="mt-1" value={pollEdit.title || ""} onChange={(event) => setPollEdit((value) => ({ ...value, title: event.target.value }))} /></div>
            <div><Label>Description</Label><Textarea className="mt-1" value={pollEdit.description || ""} onChange={(event) => setPollEdit((value) => ({ ...value, description: event.target.value }))} /></div>
            <div><Label>Prize</Label><Input className="mt-1" value={pollEdit.prize || ""} onChange={(event) => setPollEdit((value) => ({ ...value, prize: event.target.value }))} placeholder="e.g. Trophy + certificate" /></div>
            <div className="grid gap-3 sm:grid-cols-2">
              <div><Label>Registration start (IST)</Label><div className="mt-1 grid grid-cols-[1fr_110px] gap-2"><Input type="date" value={pollEdit.registration_start_date || ""} onChange={(event) => setPollEdit((value) => ({ ...value, registration_start_date: event.target.value }))} /><Input type="time" value={pollEdit.registration_start_time || "00:00"} onChange={(event) => setPollEdit((value) => ({ ...value, registration_start_time: event.target.value }))} /></div></div>
              <div><Label>Registration end (IST)</Label><div className="mt-1 grid grid-cols-[1fr_110px] gap-2"><Input type="date" value={pollEdit.registration_end_date || ""} onChange={(event) => setPollEdit((value) => ({ ...value, registration_end_date: event.target.value }))} /><Input type="time" value={pollEdit.registration_end_time || "23:59"} onChange={(event) => setPollEdit((value) => ({ ...value, registration_end_time: event.target.value }))} /></div></div>
            </div>
            <div className="grid gap-3 sm:grid-cols-2">
              <div><Label>Contest start date</Label><Input className="mt-1" type="date" value={pollEdit.contest_start_date || ""} onChange={(event) => setPollEdit((value) => ({ ...value, contest_start_date: event.target.value }))} /></div>
              <div><Label>Contest start time (IST)</Label><Input className="mt-1" type="time" value={pollEdit.contest_start_time || "00:00"} onChange={(event) => setPollEdit((value) => ({ ...value, contest_start_time: event.target.value }))} /></div>
            </div>
            <p className="text-xs text-[#64748B]">Joining closes before the contest starts. Eliminated students must wait for the next contest.</p>
            <div>
              <Label>Eligible classes</Label>
              <div className="mt-2 flex gap-4">
                {["8", "9", "10"].map((classLevel) => <label key={classLevel} className="flex items-center gap-2 text-sm"><Checkbox checked={(pollEdit.class_levels || []).includes(classLevel)} onCheckedChange={(checked) => setPollEdit((value) => ({ ...value, class_levels: checked ? [...value.class_levels, classLevel] : value.class_levels.filter((item) => item !== classLevel) }))} /> Class {classLevel}</label>)}
              </div>
            </div>
            <label className="flex items-center gap-2"><Switch checked={!!pollEdit.is_active} onCheckedChange={(checked) => setPollEdit((value) => ({ ...value, is_active: checked }))} /><span className="text-sm">Challenge active</span></label>
            <div className="flex justify-end gap-2"><Button variant="outline" onClick={() => setPollEdit(null)}>Cancel</Button><Button className="bg-[#7C3AED]" onClick={savePollEdit}>Save challenge</Button></div>
          </div>}
        </DialogContent>
      </Dialog>

      <Dialog open={!!participantsPoll} onOpenChange={(value) => { if (!value) setParticipantsPoll(null); }}>
        <DialogContent className="max-w-5xl max-h-[88vh] overflow-y-auto">
          <DialogHeader><DialogTitle className="font-serif">Participants — {participantsPoll?.title || "Consistency League"}</DialogTitle></DialogHeader>
          <div className="grid gap-4 lg:grid-cols-[1fr_320px]">
            <div>
              <div className="mb-3 flex gap-2"><Input value={participantSearch} onChange={(event) => setParticipantSearch(event.target.value)} placeholder="Search enrolled students" /><Button variant="outline" onClick={() => loadParticipants(participantsPoll, participantSearch)}><Search size={15} /></Button></div>
              {participantsLoading ? <div className="py-10 text-center text-[#64748B]">Loading participants…</div> : participants.length === 0 ? <div className="rounded-xl border border-dashed p-8 text-center text-sm text-[#64748B]">No participating students.</div> : <div className="space-y-3">
                {participants.map((participant) => <div key={participant._id} className="rounded-xl border border-slate-200 p-4">
                  <div className="flex flex-wrap items-start justify-between gap-3">
                    <div><div className="font-semibold text-[#0F1B4C]">{participant.student?.name || "Unknown student"}</div><div className="text-xs text-[#64748B]">{participant.student?.email} · {participant.student?.student_id || "No student ID"} · Class {participant.class_level}</div></div>
                    <Badge className={participant.status === "active" || participant.status === "completed" ? "bg-emerald-600" : "bg-red-600"}>{participant.status_label || participant.status}</Badge>
                  </div>
                  <div className="mt-3 grid grid-cols-2 gap-2 text-xs sm:grid-cols-4">
                    <div className="rounded-lg bg-slate-50 p-2"><span className="text-[#64748B]">Status</span><div className="font-bold">{participant.status_label || participant.status}</div></div>
                    <div className="rounded-lg bg-slate-50 p-2"><span className="text-[#64748B]">Streak</span><div className="font-bold">{participant.consecutive_participation_days || 0} days</div></div>
                    <div className="rounded-lg bg-slate-50 p-2"><span className="text-[#64748B]">Active days</span><div className="font-bold">{participant.completed_participation_days || 0}</div></div>
                    <div className="rounded-lg bg-slate-50 p-2"><span className="text-[#64748B]">Joined</span><div className="font-bold">{participant.join_date}</div></div>
                  </div>
                  <details className="mt-3 text-xs"><summary className="cursor-pointer font-semibold text-[#7C3AED]">Activity history ({participant.daily_history?.length || 0})</summary><div className="mt-2 max-h-36 overflow-auto rounded-lg bg-slate-50 p-2">{(participant.daily_history || []).map((day) => <div key={day.date} className="flex justify-between border-b border-white py-1"><span>{day.date}</span><span>{day.status} · {day.activity_count || 0} activities</span></div>)}</div></details>
                  <div className="mt-3 flex justify-end gap-2"><Button size="sm" variant="outline" onClick={() => setParticipantEdit({ ...participant })}><Pencil size={13} className="mr-1" /> Edit</Button><Button size="sm" variant="ghost" className="text-red-600" onClick={() => removeParticipant(participant)}><Trash2 size={13} className="mr-1" /> Remove</Button></div>
                </div>)}
              </div>}
            </div>
            <div className="rounded-xl border border-purple-100 bg-purple-50/50 p-4">
              <div className="font-semibold text-[#0F1B4C]">Add student</div><p className="mt-1 text-xs text-[#64748B]">A student can join once per contest and may pre-register for the next one.</p>
              <div className="mt-3 flex gap-2"><Input value={studentSearch} onChange={(event) => setStudentSearch(event.target.value)} placeholder="Name, email or ID" /><Button size="icon" variant="outline" onClick={searchStudents}><Search size={15} /></Button></div>
              <div className="mt-3 max-h-80 space-y-2 overflow-auto">{studentResults.map((student) => <div key={student._id} className="rounded-lg border bg-white p-3"><div className="text-sm font-semibold text-[#0F1B4C]">{student.name}</div><div className="text-xs text-[#64748B]">{student.email} · Class {student.class_level}</div><Button size="sm" className="mt-2 w-full bg-[#7C3AED]" onClick={() => addParticipant(student)}>Add participant</Button></div>)}</div>
            </div>
          </div>
        </DialogContent>
      </Dialog>

      <Dialog open={!!participantEdit} onOpenChange={(value) => { if (!value) setParticipantEdit(null); }}>
        <DialogContent className="max-w-md"><DialogHeader><DialogTitle className="font-serif">Edit participant</DialogTitle></DialogHeader>{participantEdit && <div className="space-y-4">
          <div><Label>Status</Label><Select value={participantEdit.status} onValueChange={(status) => setParticipantEdit((value) => ({ ...value, status }))}><SelectTrigger className="mt-1"><SelectValue /></SelectTrigger><SelectContent><SelectItem value="active">In Contest</SelectItem><SelectItem value="disqualified">Streak Broken</SelectItem><SelectItem value="completed">Winner</SelectItem></SelectContent></Select></div>
          <div><Label>Joined date</Label><Input className="mt-1" type="date" value={participantEdit.join_date || ""} onChange={(event) => setParticipantEdit((value) => ({ ...value, join_date: event.target.value }))} /></div>
          {participantEdit.status === "disqualified" && <div><Label>Reason</Label><Textarea className="mt-1" value={participantEdit.disqualification_reason || ""} onChange={(event) => setParticipantEdit((value) => ({ ...value, disqualification_reason: event.target.value }))} /></div>}
          <div className="flex justify-end gap-2"><Button variant="outline" onClick={() => setParticipantEdit(null)}>Cancel</Button><Button className="bg-[#7C3AED]" onClick={saveParticipantEdit}>Save participant</Button></div>
        </div>}</DialogContent>
      </Dialog>

      <div className="mt-6 flex flex-wrap items-center gap-2 rounded-xl border border-slate-200 bg-slate-50 p-3">
        <Select value={premiumFilter} onValueChange={setPremiumFilter}><SelectTrigger className="w-40 bg-white"><SelectValue /></SelectTrigger><SelectContent><SelectItem value="all">All access</SelectItem><SelectItem value="free">Free</SelectItem><SelectItem value="premium">Premium</SelectItem></SelectContent></Select>
        <Button size="sm" variant="outline" onClick={() => setSelectedTests(tests.map((t) => t._id))}>Select All</Button>
        <Button size="sm" variant="ghost" onClick={() => setSelectedTests([])}>Clear</Button>
        <span className="text-xs text-[#64748B]">{selectedTests.length} selected</span>
        <Button size="sm" variant="outline" onClick={() => bulkTestPremium(false)}>Mark Free</Button>
        <Button size="sm" variant="outline" onClick={() => bulkTestPremium(true)}>Mark Premium</Button>
      </div>
      <div className="mt-4 grid md:grid-cols-2 gap-4">
        {tests.map((t) => (
          <Card key={t._id} onClick={() => openEdit(t)} className="rounded-2xl border-slate-200 p-6 cursor-pointer hover:border-[#7C3AED] hover:shadow-md transition-all" data-testid={`admin-test-card-${t._id}`}>
            <input type="checkbox" className="float-right w-4 h-4 accent-[#7C3AED]" checked={selectedTests.includes(t._id)} onClick={(e) => e.stopPropagation()} onChange={(e) => setSelectedTests((s) => e.target.checked ? [...s, t._id] : s.filter((id) => id !== t._id))} />
            <div className="flex items-start justify-between">
              <div>
                <div className="flex items-center gap-2">
                  <Badge className={t.test_type === "final" ? "bg-[#7C3AED]" : "bg-slate-200 text-[#0F1B4C]"}>{t.test_type === "final" ? "FINAL" : "PRACTICE"}</Badge>
                  {t.is_published ? <Badge className="bg-green-600">PUBLISHED</Badge> : <Badge variant="outline">DRAFT</Badge>}
                  <Badge className={t.premium_only ? "bg-amber-500" : "bg-emerald-600"}>{t.premium_only ? "PREMIUM" : "FREE"}</Badge>
                </div>
                <div className="mt-3 font-serif text-xl text-[#0F1B4C] font-semibold">{t.title}</div>
                <div className="text-xs text-[#64748B] mt-1">Class {t.class_level} · {t.start_date || t.scheduled_date || t.dedication_date || "legacy anytime"} · {t.duration_minutes} min · {t.question_ids?.length || 0} qns</div>
              </div>
              <div className="flex flex-col items-end gap-2">
                <Button variant="ghost" size="icon" onClick={(e) => { e.stopPropagation(); openEdit(t); }} data-testid={`test-edit-${t._id}`}><Pencil size={16} /></Button>
                <Button variant="ghost" size="icon" onClick={(e) => { e.stopPropagation(); del(t._id); }} data-testid={`test-del-${t._id}`}><Trash2 size={16} className="text-red-500" /></Button>
              </div>
            </div>
            <div className="mt-4 flex flex-wrap gap-2">
              <Button variant="outline" size="sm" className="rounded-full" onClick={(e) => { e.stopPropagation(); togglePublish(t); }} data-testid={`test-toggle-pub-${t._id}`}>
                {t.is_published ? "Unpublish" : "Publish"}
              </Button>
              <a href={`/tests/${t._id}/result`} className="hidden" />
              <Button variant="outline" size="sm" className="rounded-full" onClick={(e) => { e.stopPropagation(); openAttempts(t); }} data-testid={`test-attempts-${t._id}`}>
                <ClipboardCheck size={14} className="mr-1" /> View attempts
              </Button>
              <Button
                size="sm"
                variant={testLbStatus[t._id] ? "outline" : "default"}
                className={testLbStatus[t._id] ? "rounded-full border-amber-300 text-amber-700 bg-amber-50" : "rounded-full bg-[#7C3AED] hover:bg-[#6D28D9] text-white"}
                onClick={(e) => { e.stopPropagation(); toggleTestLbRelease(t._id); }}
                data-testid={`test-release-lb-${t._id}`}
              >
                {testLbStatus[t._id] ? "Leaderboard Released (Hide)" : "Release Leaderboard"}
              </Button>
            </div>
          </Card>
        ))}
        {tests.length === 0 && <div className="col-span-full text-center text-[#64748B] py-10">No tests yet.</div>}
      </div>

      {/* Attempts Modal */}
      <Dialog open={attemptsOpen} onOpenChange={setAttemptsOpen}>
        <DialogContent className="max-w-3xl max-h-[85vh] overflow-y-auto">
          <DialogHeader>
            <DialogTitle className="font-serif">
              Attempts — {attemptsTest?.title}
              <span className="ml-2 text-base font-normal text-[#64748B]">({attempts.length} submitted)</span>
            </DialogTitle>
          </DialogHeader>
          {attemptsLoading ? (
            <div className="py-10 text-center text-[#64748B]">
              <RefreshCw size={18} className="animate-spin mx-auto mb-2" /> Loading attempts…
            </div>
          ) : attempts.length === 0 ? (
            <div className="py-10 text-center text-[#64748B]">No attempts yet.</div>
          ) : (
            <div className="overflow-x-auto">
              <table className="w-full text-sm">
                <thead>
                  <tr className="border-b border-slate-200 text-xs uppercase tracking-widest text-[#64748B]">
                    <th className="py-2 px-3 text-left">#</th>
                    <th className="py-2 px-3 text-left">Student</th>
                    <th className="py-2 px-3 text-right">Score</th>
                    <th className="py-2 px-3 text-right">%</th>
                    <th className="py-2 px-3 text-right">✓</th>
                    <th className="py-2 px-3 text-right">✗</th>
                    <th className="py-2 px-3 text-left">Submitted</th>
                    <th className="py-2 px-3 text-right">Edit</th>
                  </tr>
                </thead>
                <tbody>
                  {attempts.map((a, i) => (
                    <tr key={a._id} className="border-b border-slate-100 hover:bg-slate-50">
                      <td className="py-2 px-3 font-mono text-[#64748B]">{i + 1}</td>
                      <td className="py-2 px-3">
                        <div className="font-medium text-[#0F1B4C]">{a.user_name || "—"}</div>
                        <div className="text-xs text-[#64748B]">{a.user_email || ""}</div>
                      </td>
                      <td className="py-2 px-3 text-right font-mono">{a.score ?? "—"} / {a.total_marks ?? "—"}</td>
                      <td className="py-2 px-3 text-right font-mono">
                        <span className={`font-semibold ${
                          (a.percent ?? 0) >= 70 ? "text-emerald-600" :
                          (a.percent ?? 0) >= 40 ? "text-amber-600" : "text-red-500"
                        }`}>{a.percent ?? "—"}%</span>
                      </td>
                      <td className="py-2 px-3 text-right text-emerald-600 font-mono">{a.correct_count ?? "—"}</td>
                      <td className="py-2 px-3 text-right text-red-500 font-mono">{a.incorrect_count ?? "—"}</td>
                      <td className="py-2 px-3 text-xs text-[#64748B]">
                        {a.submitted_at ? new Date(a.submitted_at).toLocaleString() : "—"}
                      </td>
                      <td className="py-2 px-3 text-right"><Button variant="ghost" size="icon" onClick={() => beginAttemptEdit(a)}><Pencil size={14} /></Button></td>
                    </tr>
                  ))}
                </tbody>
              </table>
              {editingAttempt && (
                <div className="mt-4 rounded-xl border border-[#7C3AED]/20 bg-purple-50/50 p-4">
                  <div className="font-semibold text-sm text-[#0F1B4C] mb-3">Correct leaderboard result</div>
                  <div className="grid grid-cols-2 md:grid-cols-4 gap-3">
                    <div><Label>Score</Label><Input type="number" step="0.25" value={attemptEdit.score} onChange={(e) => setAttemptEdit((s) => ({ ...s, score: Number(e.target.value) }))} /></div>
                    <div><Label>Total marks</Label><Input type="number" step="0.25" value={attemptEdit.total_marks} onChange={(e) => setAttemptEdit((s) => ({ ...s, total_marks: Number(e.target.value) }))} /></div>
                    <div><Label>Percentage</Label><Input type="number" min="0" max="100" step="0.01" value={attemptEdit.percent} onChange={(e) => setAttemptEdit((s) => ({ ...s, percent: Number(e.target.value) }))} /></div>
                    <div className="flex items-end gap-2 pb-2"><Switch checked={attemptEdit.submitted} onCheckedChange={(v) => setAttemptEdit((s) => ({ ...s, submitted: v }))} /><Label>Submitted</Label></div>
                  </div>
                  <div className="mt-3 flex justify-end gap-2"><Button variant="outline" onClick={() => setEditingAttempt(null)}>Cancel</Button><Button onClick={saveAttemptEdit} className="bg-[#7C3AED]">Save correction</Button></div>
                </div>
              )}
            </div>
          )}
        </DialogContent>
      </Dialog>
      </div>
      )}
    </div>
  );
}

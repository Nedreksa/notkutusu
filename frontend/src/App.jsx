import { useCallback, useEffect, useState } from "react";
import { AuthenticatedTemplate, UnauthenticatedTemplate, useMsal } from "@azure/msal-react";
import { loginRequest } from "./auth.js";
import { api } from "./api.js";
import { track } from "./analytics.js";

export default function App() {
  const { instance, accounts } = useMsal();
  const account = accounts[0];

  return (
    <div className="app">
      <header className="topbar">
        <h1>📦 Note Box</h1>
        <AuthenticatedTemplate>
          <div className="user">
            <span>{account?.name}</span>
            <button className="ghost" onClick={() => instance.logoutRedirect()}>
              Sign out
            </button>
          </div>
        </AuthenticatedTemplate>
      </header>

      <UnauthenticatedTemplate>
        <section className="hero">
          <h2>Your course notes and study plans, all in one box.</h2>
          <p>Sign in with your Microsoft account to continue.</p>
          <button onClick={() => instance.loginRedirect(loginRequest)}>Sign in with Microsoft</button>
        </section>
      </UnauthenticatedTemplate>

      <AuthenticatedTemplate>
        <Dashboard />
      </AuthenticatedTemplate>
    </div>
  );
}

function ErrorText({ error }) {
  return error ? <p className="error">{error}</p> : null;
}

function Dashboard() {
  const [courses, setCourses] = useState([]);
  const [selected, setSelected] = useState(null);
  const [error, setError] = useState("");

  const loadCourses = useCallback(async () => {
    try {
      const data = await api("/courses");
      setCourses(data);
      setSelected((current) => data.find((c) => c.id === current?.id) ?? data[0] ?? null);
    } catch (e) {
      setError(e.message);
    }
  }, []);

  useEffect(() => {
    loadCourses();
  }, [loadCourses]);

  async function addCourse(event) {
    event.preventDefault();
    const form = new FormData(event.target);
    try {
      const course = await api("/courses", {
        method: "POST",
        body: { name: form.get("name"), code: form.get("code") || null },
      });
      track("create_course");
      event.target.reset();
      setCourses((list) => [...list, course]);
      setSelected(course);
    } catch (e) {
      setError(e.message);
    }
  }
    async function removeCourse(course) {
    if (!confirm(`Delete "${course.name}" with all of its plans and files?`)) return;
    try {
      await api(`/courses/${course.id}`, { method: "DELETE" });
      track("delete_course");
      setSelected(null);
      await loadCourses();
    } catch (e) {
      setError(e.message);
    }
  }

  return (
    <main className="layout">
      <aside className="sidebar">
        <h2>My courses</h2>
        <ul className="course-list">
          {courses.map((c) => (
            <li key={c.id}>
              <button
                className={c.id === selected?.id ? "course active" : "course"}
                onClick={() => setSelected(c)}
              >
                <strong>{c.name}</strong>
                {c.code && <small>{c.code}</small>}
              </button>
            </li>
          ))}
        </ul>
        <form className="stack" onSubmit={addCourse}>
          <input name="name" placeholder="Course name" required maxLength={100} />
          <input name="code" placeholder="Code (optional)" maxLength={20} />
          <button type="submit">Add course</button>
        </form>
        <ErrorText error={error} />
      </aside>

      <section className="content">
        {selected ? (
          <>
                        <div className="content-header">
              <h2>{selected.name}</h2>
              <button className="ghost danger" onClick={() => removeCourse(selected)}>
                Delete course
              </button>
            </div>
            <div className="panels">
              <Plans course={selected} />
              <Files course={selected} />
            </div>
          </>
        ) : (
          <p className="muted">Create your first course to get started.</p>
        )}
      </section>
    </main>
  );
}

function Plans({ course }) {
  const [plans, setPlans] = useState([]);
  const [error, setError] = useState("");

  const load = useCallback(async () => {
    try {
      setPlans(await api(`/plans?course_id=${course.id}`));
    } catch (e) {
      setError(e.message);
    }
  }, [course.id]);

  useEffect(() => {
    load();
  }, [load]);

  async function addPlan(event) {
    event.preventDefault();
    const form = new FormData(event.target);
    try {
      await api("/plans", {
        method: "POST",
        body: { course_id: course.id, title: form.get("title"), due_date: form.get("due") || null },
      });
      track("create_plan", { course_id: course.id });
      event.target.reset();
      load();
    } catch (e) {
      setError(e.message);
    }
  }

  async function toggle(plan) {
    await api(`/plans/${plan.id}`, { method: "PATCH", body: { done: !plan.done } });
    load();
  }

  async function remove(plan) {
    await api(`/plans/${plan.id}`, { method: "DELETE" });
    load();
  }

  return (
    <div className="card">
      <h3>Study plan</h3>
      <form className="row" onSubmit={addPlan}>
        <input name="title" placeholder="What will you study?" required maxLength={200} />
        <input name="due" type="date" />
        <button type="submit">Add</button>
      </form>
      <ul className="plan-list">
        {plans.map((p) => (
          <li key={p.id} className={p.done ? "done" : ""}>
            <label>
              <input type="checkbox" checked={p.done} onChange={() => toggle(p)} />
              <span>{p.title}</span>
            </label>
            {p.due_date && <small>{p.due_date}</small>}
            <button className="icon" onClick={() => remove(p)} title="Delete">✕</button>
          </li>
        ))}
        {plans.length === 0 && <li className="muted">No plans yet.</li>}
      </ul>
      <ErrorText error={error} />
    </div>
  );
}

function Files({ course }) {
  const [files, setFiles] = useState([]);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");

  const load = useCallback(async () => {
    try {
      setFiles(await api(`/files?course_id=${course.id}`));
    } catch (e) {
      setError(e.message);
    }
  }, [course.id]);

  useEffect(() => {
    load();
  }, [load]);

  // Poll while the Lambda is still processing an upload.
  useEffect(() => {
    if (!files.some((f) => f.status === "pending")) return;
    const timer = setTimeout(load, 3000);
    return () => clearTimeout(timer);
  }, [files, load]);

  async function upload(event) {
    const file = event.target.files[0];
    event.target.value = "";
    if (!file) return;
    setBusy(true);
    setError("");
    try {
      const up = await api("/files/upload-url", {
        method: "POST",
        body: { course_id: course.id, filename: file.name, content_type: file.type, size: file.size },
      });
      const put = await fetch(up.upload_url, { method: "PUT", headers: up.required_headers, body: file });
      if (!put.ok) throw new Error(`Upload failed (${put.status})`);
      track("upload_note", { file_type: file.type, size_kb: Math.round(file.size / 1024) });
      await load();
    } catch (e) {
      setError(e.message);
    } finally {
      setBusy(false);
    }
  }

  async function remove(f) {
    await api(`/files/${f.id}`, { method: "DELETE" });
    load();
  }

  return (
    <div className="card">
      <h3>Notes &amp; files</h3>
      <label className={busy ? "upload busy" : "upload"}>
        {busy ? "Uploading…" : "Upload a note (JPG, PNG, WEBP, PDF · max 10 MB)"}
        <input type="file" accept="image/jpeg,image/png,image/webp,application/pdf" onChange={upload} disabled={busy} hidden />
      </label>
      <ul className="file-grid">
        {files.map((f) => (
          <li key={f.id} className="file">
            <div className="thumb">
              {f.thumb_url ? <img src={f.thumb_url} alt={f.filename} /> : <span>{f.content_type === "application/pdf" ? "PDF" : "…"}</span>}
            </div>
            <div className="meta">
              <strong title={f.filename}>{f.filename}</strong>
              <small>
                <span className={`badge ${f.status}`}>{f.status}</span>
                {f.pages ? ` · ${f.pages} pages` : ""}
                {f.width ? ` · ${f.width}×${f.height}` : ""}
              </small>
              {f.error && <small className="error">{f.error}</small>}
              <div className="actions">
                {f.download_url && <a href={f.download_url} target="_blank" rel="noreferrer">Open</a>}
                <button className="icon" onClick={() => remove(f)} title="Delete">✕</button>
              </div>
            </div>
          </li>
        ))}
        {files.length === 0 && <li className="muted">No files yet.</li>}
      </ul>
      <ErrorText error={error} />
    </div>
  );
}
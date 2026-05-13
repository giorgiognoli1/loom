import React, { useState, useEffect } from 'react';
import axios from 'axios';
import { Loader2, Download, Play, CheckCircle2, AlertCircle, Terminal } from 'lucide-react';

const API_BASE = "http://localhost:8050";

function App() {
  const [view, setView] = useState('login'); // login | dashboard
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [status, setStatus] = useState({
    is_running: false,
    progress: 0,
    total: 0,
    current_video: '',
    logs: [],
    results: []
  });
  const [transcripts, setTranscripts] = useState([]);

  useEffect(() => {
    let interval;
    if (status.is_running) {
      interval = setInterval(fetchStatus, 2000);
    } else {
      fetchTranscripts();
    }
    return () => clearInterval(interval);
  }, [status.is_running]);

  const fetchStatus = async () => {
    try {
      const res = await axios.get(`${API_BASE}/api/status`);
      setStatus(res.data);
      if (!res.data.is_running) {
        fetchTranscripts();
      }
    } catch (err) {
      console.error("Error fetching status", err);
    }
  };

  const fetchTranscripts = async () => {
    try {
      const res = await axios.get(`${API_BASE}/api/transcripts`);
      // Sort by timestamp newest first
      const sorted = res.data.sort((a, b) => new Date(b.timestamp) - new Date(a.timestamp));
      setTranscripts(sorted);
    } catch (err) {
      console.error("Error fetching transcripts", err);
    }
  };

  const handleStart = async (e) => {
    e.preventDefault();
    try {
      await axios.post(`${API_BASE}/api/start-extraction`, { email, password });
      setStatus(prev => ({ ...prev, is_running: true }));
      setView('dashboard');
    } catch (err) {
      alert("Error starting extraction: " + err.response?.data?.detail || err.message);
    }
  };

  const downloadTranscript = (t) => {
    const blob = new Blob([t.transcript], { type: 'text/plain' });
    const url = window.URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `${t.title.replace(/[^a-z0-9]/gi, '_')}.txt`;
    a.click();
  };

  const downloadCSV = () => {
    if (transcripts.length === 0) return;
    const headers = ["Title", "Date", "URL", "Transcript"];
    const rows = transcripts.map(t => [
      `"${t.title.replace(/"/g, '""')}"`,
      t.timestamp,
      t.url,
      `"${t.transcript.replace(/"/g, '""').substring(0, 32000)}"` // Limit for CSV cells
    ]);
    const csvContent = [headers, ...rows].map(e => e.join(",")).join("\n");
    const blob = new Blob([csvContent], { type: 'text/csv;charset=utf-8;' });
    const url = window.URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `loom_transcripts_${new Date().toISOString().split('T')[0]}.csv`;
    a.click();
  };

  if (view === 'login') {
    return (
      <div className="glass-card fade-in" style={{ maxWidth: '450px', margin: '0 auto' }}>
        <h1>Loom Extractor</h1>
        <p>Extract all transcripts from your Loom account locally without third-party services.</p>
        
        <form onSubmit={handleStart}>
          <div className="input-group">
            <label>Loom Email</label>
            <input 
              type="email" 
              placeholder="email@example.com" 
              value={email}
              onChange={(e) => setEmail(e.target.value)}
              required
            />
          </div>
          <div className="input-group">
            <label>Loom Password</label>
            <input 
              type="password" 
              placeholder="••••••••" 
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              required
            />
          </div>
          <button type="submit">
            <Play size={18} />
            Start Extraction
          </button>
        </form>
        <div style={{ marginTop: '1.5rem', fontSize: '0.8rem', color: 'var(--text-dim)', textAlign: 'center' }}>
          Your credentials are only used locally to log in via a secure browser instance.
        </div>
      </div>
    );
  }

  return (
    <div className="dashboard fade-in">
      <div className="main-content">
        <header style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '2rem' }}>
          <div>
            <h1>Your Transcripts</h1>
            <p style={{ margin: 0 }}>Browse and download your extracted Loom transcripts.</p>
          </div>
          <div style={{ display: 'flex', gap: '0.5rem' }}>
            {transcripts.length > 0 && (
              <>
                <button 
                  onClick={downloadCSV}
                  style={{ width: 'auto', background: 'var(--success)', padding: '0.6rem 1.2rem' }}
                >
                  <Download size={18} />
                  Export CSV
                </button>
                <button 
                  onClick={async () => {
                    const res = await axios.get(`${API_BASE}/api/export`);
                    const blob = new Blob([JSON.stringify(res.data, null, 2)], { type: 'application/json' });
                    const url = window.URL.createObjectURL(blob);
                    const a = document.createElement('a');
                    a.href = url;
                    a.download = `loom_transcripts_export.json`;
                    a.click();
                  }}
                  style={{ width: 'auto', background: 'rgba(255,255,255,0.1)', padding: '0.6rem 1.2rem' }}
                >
                  <Download size={18} />
                  JSON
                </button>
              </>
            )}
          </div>
        </header>

        <div className="glass-card" style={{ padding: '0', overflow: 'hidden' }}>
          <table className="transcript-table">
            <thead>
              <tr>
                <th>Video Title</th>
                <th>Date</th>
                <th>Transcript Preview</th>
                <th style={{ textAlign: 'right' }}>Actions</th>
              </tr>
            </thead>
            <tbody>
              {transcripts.map((t, i) => (
                <tr key={i}>
                  <td style={{ fontWeight: '500', maxWidth: '300px' }}>{t.title}</td>
                  <td style={{ color: 'var(--text-dim)', fontSize: '0.85rem' }}>{t.timestamp.split(' ')[0]}</td>
                  <td style={{ color: 'var(--text-dim)', fontSize: '0.85rem', maxWidth: '400px' }}>
                    <div className="preview-text">{t.transcript}</div>
                  </td>
                  <td style={{ textAlign: 'right' }}>
                    <button 
                      onClick={() => downloadTranscript(t)}
                      style={{ width: 'auto', background: 'rgba(255,255,255,0.05)', padding: '0.4rem 0.8rem', fontSize: '0.8rem' }}
                    >
                      <Download size={14} />
                      TXT
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
          {transcripts.length === 0 && !status.is_running && (
            <div style={{ textAlign: 'center', padding: '5rem', color: 'var(--text-dim)' }}>
              No transcripts found yet. Start an extraction to populate this table.
            </div>
          )}
        </div>
      </div>

      <div className="sidebar">
        <div className="status-card glass-card" style={{ padding: '1.5rem', borderRadius: '16px' }}>
          <h2 style={{ fontSize: '1.2rem', marginBottom: '1rem', display: 'flex', alignItems: 'center', gap: '0.5rem' }}>
            {status.is_running ? <Loader2 className="spinner" size={20} /> : <CheckCircle2 size={20} color="var(--success)" />}
            {status.is_running ? 'Extracting...' : 'System Ready'}
          </h2>
          
          {status.is_running && (
            <>
              <div style={{ fontSize: '0.9rem', marginBottom: '0.5rem' }}>
                Processing: <span style={{ color: 'var(--accent)' }}>{status.current_video || 'Initializing...'}</span>
              </div>
              <div className="progress-bar">
                <div 
                  className="progress-fill" 
                  style={{ width: `${(status.progress / (status.total || 1)) * 100}%` }}
                ></div>
              </div>
              <div style={{ fontSize: '0.8rem', textAlign: 'right', color: 'var(--text-dim)' }}>
                {status.progress} / {status.total} videos
              </div>
            </>
          )}

          <div style={{ marginTop: '1.5rem' }}>
            <div style={{ display: 'flex', alignItems: 'center', gap: '0.5rem', marginBottom: '0.5rem', fontSize: '0.875rem' }}>
              <Terminal size={14} />
              <span>Live Logs</span>
            </div>
            <div className="logs">
              {status.logs.map((log, i) => (
                <div key={i} className="log-entry">{log}</div>
              ))}
              {status.logs.length === 0 && <div style={{ opacity: 0.5 }}>Waiting for logs...</div>}
            </div>
          </div>

          {!status.is_running && (
            <button 
              onClick={() => setView('login')}
              style={{ marginTop: '1rem', background: 'transparent', border: '1px solid var(--surface-border)' }}
            >
              Start New Extraction
            </button>
          )}
        </div>
      </div>
      
      <style>{`
        .spinner { animation: spin 2s linear infinite; }
        @keyframes spin { 100% { transform: rotate(360deg); } }
      `}</style>
    </div>
  );
}

export default App;

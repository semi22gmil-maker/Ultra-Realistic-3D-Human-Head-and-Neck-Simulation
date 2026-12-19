import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';

type EventRow = { timestamp_ms: number | null; millis: number; type: string; source: string; details: string; state: string; command: string; left_pwm: number; right_pwm: number; pitch: number | null; roll: number | null; accel_x: number | null; accel_y: number | null; accel_z: number | null; ky033: boolean | null; location_source: string; prev_hash?: string; hash?: string };
type Mode = 'demo' | 'esp32';
type FeatureKey = 'gaze' | 'hash' | 'autonomy' | 'drift' | 'duress';
const initialDemoRows: EventRow[] = [
  { timestamp_ms: Date.now() - 120000, millis: 18420, type: 'system', source: 'app', details: 'Demo local: started without ESP32', state: 'ok', command: 'S', left_pwm: 0, right_pwm: 0, pitch: null, roll: null, accel_x: null, accel_y: null, accel_z: null, ky033: null, location_source: 'none' },
  { timestamp_ms: Date.now() - 60000, millis: 78420, type: 'motion', source: 'eye', details: 'Demo sample — forward movement', state: 'ok', command: 'F', left_pwm: 180, right_pwm: 180, pitch: 5.2, roll: -1.1, accel_x: null, accel_y: null, accel_z: null, ky033: null, location_source: 'simulated' },
  { timestamp_ms: Date.now() - 15000, millis: 123420, type: 'safety', source: 'sensor', details: 'Demo sample — safety stop simulated', state: 'blocked', command: 'S', left_pwm: 0, right_pwm: 0, pitch: null, roll: null, accel_x: null, accel_y: null, accel_z: null, ky033: null, location_source: 'none' },
];
const featureNames: Record<FeatureKey, string> = { gaze: 'Gaze-Intent & Fatigue Gating', hash: 'Hash-Chained SHA-256', autonomy: 'Shared Autonomy / Soft Override', drift: 'Drift Self-Compensation', duress: 'Eye-PIN & Duress Pattern' };
const steps = [
  { label: 'بدء حركة للأمام', type: 'motion', command: 'F', pitch: 4, roll: 0, yaw: 0, pwm: 170, details: 'intent=forward; head pose preview', state: 'ok' },
  { label: 'انعطاف يسار', type: 'motion', command: 'L', pitch: 1, roll: -12, yaw: -18, pwm: 145, details: 'turn=left; shared-autonomy soft override preview', state: 'ok' },
  { label: 'رصد ميل / عائق', type: 'alert', command: 'S', pitch: 18, roll: -7, yaw: -10, pwm: 0, details: 'tilt=simulated; obstacle=simulated; no physical sensor reading', state: 'warn' },
  { label: 'تنبيه أمان', type: 'safety', command: 'S', pitch: 8, roll: -2, yaw: -4, pwm: 0, details: 'fatigue gate / duress-pattern preview; safety alert only', state: 'blocked' },
  { label: 'توقف آمن', type: 'motion', command: 'S', pitch: 0, roll: 0, yaw: 0, pwm: 0, details: 'safe stop; simulated sequence complete', state: 'ok' },
] as const;
const featureEvent: Partial<Record<number, FeatureKey>> = { 1: 'autonomy', 2: 'gaze', 3: 'duress', 4: 'drift' };
const fmtTime = (ms: number | null) => {
  if (ms === null) return '—';
  const d = new Date(ms); const pad = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}:${pad(d.getSeconds())}`;
};
export const BlackboxPanel: React.FC<{ onDemoModeChange: (active: boolean) => void; onDemoPose: (pose: { pitch: number; roll: number; yaw: number } | null) => void }> = ({ onDemoModeChange, onDemoPose }) => {
  const [host, setHost] = useState(() => localStorage.getItem('bb-host') || '192.168.4.1');
  const [mode, setMode] = useState<Mode>('demo');
  const [rows, setRows] = useState<EventRow[]>(initialDemoRows);
  const [demoRowsState, setDemoRowsState] = useState<EventRow[]>(initialDemoRows);
  const [type, setType] = useState('');
  const [search, setSearch] = useState('');
  const [error, setError] = useState('');
  const [feedback, setFeedback] = useState('');
  const [exportText, setExportText] = useState('');
  const [exportFormat, setExportFormat] = useState<'jsonl' | 'csv'>('jsonl');
  const [reportVisible, setReportVisible] = useState(false);
  const [busy, setBusy] = useState(false);
  const [running, setRunning] = useState(false);
  const [stepLabel, setStepLabel] = useState('جاهز للتجربة');
  const [features, setFeatures] = useState<Record<FeatureKey, boolean>>({ gaze: true, hash: true, autonomy: true, drift: true, duress: true });
  const hashTail = useRef('GENESIS');
  const cancelled = useRef(false);
  const base = `http://${host.trim()}`;

  const refresh = useCallback(async () => {
    if (mode === 'demo') { setRows(demoRowsState); setError(''); return; }
    setBusy(true);
    try { const u = new URL('/api/blackbox', base); if (type) u.searchParams.set('type', type); const r = await fetch(u.toString(), { signal: AbortSignal.timeout(5000) }); if (!r.ok) throw new Error(`HTTP ${r.status}`); setRows(await r.json()); setError(''); }
    catch (e) { setError(`تعذّر الاتصال بـ ESP32 (${String(e)}). يمكنك استخدام Demo/Offline أو التحقق من الشبكة.`); }
    finally { setBusy(false); }
  }, [base, mode, type, demoRowsState]);

  useEffect(() => { localStorage.setItem('bb-host', host); }, [host]);
  useEffect(() => { onDemoModeChange(mode === 'demo'); return () => onDemoModeChange(false); }, [mode, onDemoModeChange]);
  useEffect(() => () => { cancelled.current = true; onDemoPose(null); }, [onDemoPose]);
  useEffect(() => { if (mode !== 'esp32') { setRows(demoRowsState); setError(''); return; } void fetch(`${base}/api/blackbox/time?epoch_ms=${Date.now()}`, { method: 'POST' }).catch(() => undefined); void refresh(); }, [mode, base, refresh, demoRowsState]);

  const appendDemo = async (row: EventRow) => {
    if (features.hash) {
      const previous = hashTail.current;
      const bytes = new TextEncoder().encode(`${previous}|${JSON.stringify(row)}`);
      const digest = await crypto.subtle.digest('SHA-256', bytes);
      const hash = Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2, '0')).join('');
      row = { ...row, prev_hash: previous, hash }; hashTail.current = hash;
    }
    setDemoRowsState(prev => [...prev, row]); setRows(prev => [...prev, row]);
  };
  const autoDemo = async () => {
    if (mode !== 'demo' || running) return;
    cancelled.current = false; setRunning(true); setStepLabel('بدء تسلسل العرض…');
    for (let i = 0; i < steps.length && !cancelled.current; i++) {
      const s = steps[i]; setStepLabel(s.label); onDemoPose({ pitch: s.pitch, roll: s.roll, yaw: s.yaw });
      const now = Date.now();
      await appendDemo({ timestamp_ms: now, millis: now % 86400000, type: s.type, source: 'app', details: `[SIMULATED] ${s.details}`, state: s.state, command: s.command, left_pwm: s.pwm, right_pwm: s.pwm, pitch: s.pitch, roll: s.roll, accel_x: null, accel_y: null, accel_z: null, ky033: null, location_source: 'simulated' });
      const feature = featureEvent[i];
      if (feature && features[feature]) {
        const t = Date.now(); await appendDemo({ timestamp_ms: t, millis: t % 86400000, type: feature === 'duress' || feature === 'gaze' ? 'safety' : 'system', source: 'app', details: `[SIMULATED PREVIEW] ${featureNames[feature]} — preview only; no biometric/auth action`, state: feature === 'duress' ? 'warn' : 'ok', command: s.command, left_pwm: s.pwm, right_pwm: s.pwm, pitch: s.pitch, roll: s.roll, accel_x: null, accel_y: null, accel_z: null, ky033: null, location_source: 'simulated' });
      }
      await new Promise(resolve => window.setTimeout(resolve, 1050));
    }
    onDemoPose(null); setStepLabel(cancelled.current ? 'تم إيقاف العرض' : 'اكتمل العرض — توقف آمن'); setRunning(false);
  };
  const stopDemo = () => { cancelled.current = true; onDemoPose(null); setStepLabel('تم طلب التوقف الآمن'); };
  const toggleFeature = (key: FeatureKey) => setFeatures(prev => ({ ...prev, [key]: !prev[key] }));
  const changeMode = (next: Mode) => {
    if (next === mode) return;
    if (mode === 'demo' && running) { cancelled.current = true; onDemoPose(null); }
    onDemoModeChange(next === 'demo'); setMode(next);
  };
  const addDemoEvent = () => { const now = Date.now(); void appendDemo({ timestamp_ms: now, millis: now % 86400000, type: 'system', source: 'app', details: '[SIMULATED] manual preview event', state: 'ok', command: 'S', left_pwm: 0, right_pwm: 0, pitch: null, roll: null, accel_x: null, accel_y: null, accel_z: null, ky033: null, location_source: 'none' }); };
  const serializeRows = (format: 'jsonl' | 'csv', sourceRows: EventRow[]) => format === 'jsonl'
    ? sourceRows.map(row => JSON.stringify(row)).join('\n') + (sourceRows.length ? '\n' : '')
    : 'timestamp_ms,millis,type,source,details,state,command,left_pwm,right_pwm,location_source,prev_hash,hash\n' + sourceRows.map(r => [r.timestamp_ms ?? '', r.millis, r.type, r.source, `"${r.details.replaceAll('"', '""')}"`, r.state, r.command, r.left_pwm, r.right_pwm, r.location_source, r.prev_hash ?? '', r.hash ?? ''].join(',')).join('\n');
  const download = async (format: 'jsonl' | 'csv') => {
    setExportFormat(format); setFeedback(''); setError(''); setExportText('');
    try {
      const data = mode === 'demo' ? serializeRows(format, demoRowsState) : await (async () => {
        const response = await fetch(`${base}/api/blackbox/download?format=${format}`, { signal: AbortSignal.timeout(10000) });
        if (!response.ok) throw new Error(`HTTP ${response.status}`);
        return response.text();
      })();
      setExportText(data);
      const url = URL.createObjectURL(new Blob([data], { type: format === 'csv' ? 'text/csv;charset=utf-8' : 'application/x-ndjson;charset=utf-8' }));
      const a = document.createElement('a'); a.href = url; a.download = `blackbox-${mode === 'demo' ? 'demo' : 'esp32'}.${format}`; document.body.appendChild(a); a.click(); a.remove(); window.setTimeout(() => URL.revokeObjectURL(url), 1500);
      setFeedback('تم تجهيز التنزيل. إذا منع إطار المعاينة حفظ الملف، انسخ المحتوى من مربع التصدير أدناه واحفظه يدويًا بامتداد .' + format + '.');
    } catch (e) {
      const msg = String(e);
      if (mode === 'demo') setExportText(serializeRows(format, demoRowsState));
      else setExportText(`Direct ESP32 download URL: ${base}/api/blackbox/download?format=${format}\\nانسخ هذا الرابط وافتحه في تبويب متصفح عادي على شبكة ESP32 إذا منع iframe طلب HTTP.`);
      setError(`تعذّر جلب الملف (${msg}). ${mode === 'esp32' ? 'قد يمنع iframe اتصال HTTP أو التنزيل؛ انسخ رابط API من مربع البديل أدناه وافتحه مباشرة على شبكة ESP32.' : 'يمكن نسخ سجل المعاينة من مربع التصدير.'}`);
    }
  };
  const copyExport = async () => {
    const area = document.getElementById('blackbox-export-text') as HTMLTextAreaElement | null;
    if (!exportText) return;
    try { await navigator.clipboard.writeText(exportText); setFeedback('نُسخ السجل إلى الحافظة.'); }
    catch { area?.focus(); area?.select(); setFeedback('تعذّر النسخ الآلي بسبب صلاحيات المتصفح؛ تم تحديد النص. استخدم Ctrl+C أو ⌘+C.'); }
  };
  const clear = async () => {
    if (!window.confirm(mode === 'demo' ? 'مسح أحداث المعاينة المحلية؟' : 'تأكيد مسح سجل ESP32؟ نزّل نسخة أولًا إن لزم.')) return;
    if (mode === 'demo') { setDemoRowsState([]); setRows([]); hashTail.current = 'GENESIS'; return; }
    try { const r = await fetch(`${base}/api/blackbox/clear`, { method: 'POST' }); if (!r.ok) throw new Error(`HTTP ${r.status}`); await refresh(); } catch { setError('فشل مسح السجل من ESP32'); }
  };
  const printReport = () => {
    const reportRows = shown.map(r => `${fmtTime(r.timestamp_ms)} | millis ${r.millis} | ${r.type} | ${r.state} | ${r.details} | ${r.command} P${r.pitch ?? '—'} R${r.roll ?? '—'}`).join('\n');
    setExportText(`EyeVoice Blackbox session report (${mode === 'demo' ? 'SIMULATED PREVIEW' : 'ESP32'})\nTotal: ${shown.length} | Motion: ${motionCount} | Safety: ${safetyCount} | System: ${mode}\n\n${reportRows}`);
    setFeedback('عُرض التقرير داخل الصفحة لتجاوز قيود النوافذ المنبثقة. استخدم زر «طباعة التقرير» أو Ctrl+P؛ إن منع iframe الطباعة، انسخ التقرير أدناه.');
    setReportVisible(true);
  };
  const shown = useMemo(() => rows.filter(r => (!type || r.type === type) && JSON.stringify(r).toLowerCase().includes(search.toLowerCase())), [rows, search, type]);
  const motionCount = rows.filter(r => r.type === 'motion').length;
  const safetyCount = rows.filter(r => r.type === 'safety' || r.state === 'blocked' || r.state === 'warn').length;

  return <section dir="rtl" className="rounded-xl border border-amber-600/60 bg-zinc-950/95 p-4 text-zinc-100 space-y-3 shadow-[0_0_24px_rgba(245,158,11,.12)]">
    <div className="flex flex-wrap items-center justify-between gap-2"><div><h2 className="font-bold text-amber-300 text-base">📦 الصندوق الأسود — سجل الأحداث والقياسات</h2><p className="text-[11px] text-zinc-400">واجهة مباشرة: معاينة محلية أو سجلات ESP32.</p></div><div className="flex gap-1 rounded-lg border border-zinc-700 bg-zinc-900 p-1"><button onClick={() => changeMode('demo')} className={`rounded px-3 py-1.5 text-xs font-bold ${mode === 'demo' ? 'bg-amber-700 text-white' : 'text-zinc-400'}`}>🧪 Demo / Offline</button><button onClick={() => changeMode('esp32')} className={`rounded px-3 py-1.5 text-xs font-bold ${mode === 'esp32' ? 'bg-emerald-800 text-white' : 'text-zinc-400'}`}>🔌 ESP32</button></div></div>
    {mode === 'demo' && <div className="rounded-lg border border-amber-700/50 bg-amber-950/30 p-3"><div className="flex flex-wrap items-center gap-2"><strong className="text-amber-200">ميزات ابتكارية — simulated / معاينة فقط</strong>{(Object.keys(featureNames) as FeatureKey[]).map(key => <label key={key} className="flex items-center gap-1 rounded bg-zinc-900 px-2 py-1 text-[11px] cursor-pointer"><input type="checkbox" checked={features[key]} onChange={() => toggleFeature(key)} />{featureNames[key]}</label>)}</div><p className="mt-2 text-[11px] text-amber-100/80">لا تنفّذ هذه الخيارات تحققًا حيويًا أو قراءة حساسات، ولا تُرسل أوامر حركة إلى العتاد. التحقق النهائي من سلسلة التجزئة يجب أن يتم على العتاد.</p></div>}
    <div className="flex flex-wrap gap-2">{mode === 'esp32' && <input aria-label="عنوان ESP32" value={host} onChange={e => setHost(e.target.value)} placeholder="192.168.4.1" className="rounded bg-zinc-800 px-3 py-2 text-sm" />}{mode === 'demo' && <span className="rounded border border-amber-800 bg-amber-950/60 px-3 py-2 text-xs text-amber-200">محلي · لا يتطلب ESP32</span>}
      <select value={type} onChange={e => setType(e.target.value)} className="rounded bg-zinc-800 px-3 py-2 text-sm"><option value="">كل الأنواع</option>{['motion','safety','auth','alert','system'].map(x => <option key={x}>{x}</option>)}</select><input value={search} onChange={e => setSearch(e.target.value)} placeholder="بحث في السجل" className="rounded bg-zinc-800 px-3 py-2 text-sm" />
      <button disabled={busy} onClick={() => void refresh()} className="rounded bg-cyan-800 px-3 py-2">{busy ? 'جارٍ التحديث…' : 'تحديث'}</button>{mode === 'demo' && <><button disabled={running} onClick={() => void autoDemo()} className="rounded bg-amber-600 px-3 py-2 font-bold disabled:opacity-50">▶ تشغيل Auto-Demo</button><button onClick={addDemoEvent} className="rounded bg-amber-900 px-3 py-2">إضافة حدث</button></>}{running && <button onClick={stopDemo} className="rounded bg-red-800 px-3 py-2">إيقاف آمن</button>}
      <button onClick={() => download('jsonl')} className="rounded bg-emerald-800 px-3 py-2">تنزيل JSONL</button><button onClick={() => download('csv')} className="rounded bg-emerald-800 px-3 py-2">تنزيل CSV</button><button onClick={printReport} className="rounded bg-sky-800 px-3 py-2">طباعة / PDF</button><button onClick={() => void clear()} className="rounded bg-red-900 px-3 py-2">مسح بعد التأكيد</button></div>
    {mode === 'demo' && <p aria-live="polite" className="rounded bg-zinc-900 px-3 py-2 text-xs text-cyan-200">🎬 {stepLabel} · لا يتم بث أوامر للكرسي</p>}{error && <p role="alert" className="text-amber-300 text-sm">{error}</p>}{feedback && <p role="status" className="rounded border border-cyan-800 bg-cyan-950/40 p-2 text-xs text-cyan-200">{feedback}</p>}
    {exportText && <div className="space-y-2 rounded border border-zinc-700 bg-zinc-900 p-3"><div className="flex items-center justify-between gap-2"><strong className="text-sm">نسخة قابلة للنسخ ({exportFormat})</strong><button onClick={() => void copyExport()} className="rounded bg-cyan-800 px-3 py-1.5 text-xs">نسخ السجل</button></div><textarea id="blackbox-export-text" readOnly value={exportText} rows={6} dir="ltr" className="w-full rounded bg-black p-2 font-mono text-xs text-zinc-200" onFocus={e => e.currentTarget.select()} /><p className="text-[11px] text-zinc-400">إذا حظر sandbox التنزيل أو الحافظة: حدّد النص ثم استخدم Ctrl+C / ⌘+C، والصقه في ملف بالامتداد {exportFormat}.</p></div>}
    {reportVisible && <section id="blackbox-print-report" className="rounded-lg bg-white p-5 text-black"><style>{`@media print { body * { visibility:hidden !important; } #blackbox-print-report, #blackbox-print-report * { visibility:visible !important; } #blackbox-print-report { display:block !important; position:absolute !important; inset:0 auto auto 0 !important; width:100% !important; color:#111 !important; background:white !important; } }`}</style><div className="mb-3 flex items-center justify-between gap-2"><div><h2 className="text-lg font-bold">تقرير جلسة الصندوق الأسود {mode === 'demo' ? '(SIMULATED PREVIEW)' : '(ESP32)'}</h2><p className="text-xs">الإجمالي {shown.length} · حركة {motionCount} · تنبيهات الأمان {safetyCount} · النظام {mode === 'demo' ? 'Demo / Offline' : 'ESP32'}</p></div><button className="rounded bg-zinc-800 px-3 py-2 text-white print:hidden" onClick={() => { try { window.print(); } catch { setFeedback('تعذّرت الطباعة داخل iframe؛ استخدم Ctrl+P أو انسخ التقرير النصي أدناه.'); } }}>طباعة التقرير / حفظ PDF</button></div><div className="overflow-auto"><table className="w-full text-right text-xs"><thead><tr><th>التاريخ والوقت</th><th>millis</th><th>النوع</th><th>الحالة</th><th>التفاصيل</th><th>الاتجاه / الميل</th></tr></thead><tbody>{shown.map((r,i)=><tr key={`report-${i}`}><td dir="ltr" className="font-mono">{fmtTime(r.timestamp_ms)}</td><td dir="ltr">{r.millis}</td><td>{r.type}</td><td>{r.state}</td><td>{r.details}</td><td dir="ltr">{r.command} · P{r.pitch ?? '—'} / R{r.roll ?? '—'}</td></tr>)}</tbody></table></div></section>}
    <div className="grid grid-cols-2 gap-2 md:grid-cols-4">{[['إجمالي الأحداث', rows.length], ['أوامر الحركة', motionCount], ['تنبيهات الأمان', safetyCount], ['حالة النظام', mode === 'demo' ? 'DEMO · simulated' : error ? 'غير متصل' : 'ESP32']].map(([label, value]) => <div key={String(label)} className="rounded-lg border border-zinc-700 bg-zinc-900 px-3 py-2"><div className="text-[10px] text-zinc-400">{label}</div><strong className="text-sm text-white">{value}</strong></div>)}</div>
    <div className="overflow-auto max-h-64"><table className="w-full text-right text-xs"><thead><tr className="text-zinc-400"><th>التاريخ والوقت</th><th>millis</th><th>الحدث</th><th>الحالة</th><th>المصدر والتفاصيل</th><th>اتجاه / ميل</th>{mode === 'demo' && features.hash && <th>SHA-256 / prev</th>}</tr></thead><tbody>{shown.slice().reverse().map((r,i)=><tr key={`${r.millis}-${i}`} className="border-t border-zinc-800"><td dir="ltr" className="whitespace-nowrap text-left font-mono">{fmtTime(r.timestamp_ms)}</td><td dir="ltr" className="font-mono">{r.millis}</td><td>{r.type}</td><td>{r.state}</td><td>{r.source}: {r.details}</td><td dir="ltr" className="text-left font-mono">{r.command} · {r.left_pwm}/{r.right_pwm} · P {r.pitch ?? '—'} / R {r.roll ?? '—'}</td>{mode === 'demo' && features.hash && <td dir="ltr" className="max-w-44 truncate font-mono" title={`prev=${r.prev_hash ?? '—'} hash=${r.hash ?? '—'}`}>{r.hash ? `${r.hash.slice(0,12)}… ← ${r.prev_hash?.slice(0,8)}` : 'لم يدخل السلسلة بعد'}</td>}</tr>)}</tbody></table></div>
    {shown.length === 0 && <p className="py-4 text-center text-sm text-zinc-500">لا توجد أحداث تطابق البحث والفلتر.</p>}
    <p className="text-[11px] text-zinc-500">تنسيق الوقت YYYY-MM-DD HH:mm:ss بأرقام لاتينية مع millis. قيم IMU/KY-033 غير المتاحة لا تُختلق؛ المزايا المحاكاة ليست خصائص سلامة إنتاجية.</p>
  </section>;
};

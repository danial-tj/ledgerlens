import React, { useEffect, useMemo, useState, useRef } from "react";
import { AppState, Platform, Pressable, ScrollView, StyleSheet, Switch, Text, TextInput, View } from "react-native";
import { SafeAreaProvider, SafeAreaView } from "react-native-safe-area-context";
import { useFonts } from "expo-font";
import Svg, { Circle, Path } from "react-native-svg";
import * as Crypto from "expo-crypto";
import * as Network from "expo-network";
import * as SecureStore from "expo-secure-store";
import { openDatabaseSync } from "expo-sqlite";
import { active, history, owner, pending, prepare, start, stop, sync, type Account,
  deadline, deferAccount, rateLimitUntil } from "./src/ledger";
import { simulator } from "./src/simulation";

type Matter = { id: number; client: string; name: string; currency: string };
type Session = Account & { name: string; workspace: string; token: string; matters: Matter[] };
type Draft = { total_cents: number; provisional: boolean; currency: string;
  audit_events: { event_type: string; time_entry_id: number | null }[];
  entries: {id: number; note: string; included: boolean; amount_cents: number}[] };
const db = openDatabaseSync("ledgerlens.sqlite");
prepare(db);
const sessionKey = "ledgerlens.local.session";
const tabs = ["Today", "Pending", "Draft"] as const;
const endpoint = Platform.OS === "android" ? "http://10.0.2.2:3100" : "http://127.0.0.1:3100";
const elapsed = (seconds: number) => [Math.floor(seconds / 3600), Math.floor(seconds / 60) % 60, seconds % 60]
  .map(n => String(n).padStart(2, "0")).join(":");
const amount = (cents: number) => "$" + (cents / 100).toFixed(2);

async function request(session: {server: string; token: string}, path: string, body?: string) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 12000);
  try {
    const response = await fetch(session.server + "/api/v1/" + path, {
      method: body ? "POST" : "GET", headers: { Authorization: "Bearer " + session.token,
        "Content-Type": "application/json", Accept: "application/json" },
      credentials: "omit", body, signal: controller.signal
    });
    // Some proxies send a plain-text 429. Its Retry-After still applies.
    const data = response.status === 429 ? {message: "The server asked us to wait."} : await response.json();
    return {data, status: response.status, message: data.message, retryAfter: response.headers.get("retry-after")};
  } finally { clearTimeout(timer); }
}

const accent = "#006fcf";
const navy = "#00175a";
const ink = "#172640";
const muted = "#5d6b80";
const line = "#e0e6ef";

function Brand() {
  return <View style={s.brandRow} accessible accessibilityLabel="LedgerLens">
    <Svg width={29} height={29} viewBox="0 0 36 36" fill={accent}>
      <Path d="M2 7 10 3v19c0 4.2 2.7 6.8 7 6.8h11l-3.5 6H15C6.9 34.8 2 30 2 22Z"/>
      <Path d="M13.5 5 21.5 1v15.5c0 1.9.9 2.8 2.9 2.8H35l-3.7 6.2h-12c-3.9 0-5.8-2.3-5.8-6.1Z"/>
      <Path d="M25 15.5V5h8.2c0 6.3-3.3 10.5-8.2 10.5Z"/>
    </Svg>
    <Text style={s.brand}>LedgerLens</Text>
  </View>;
}

function TabGlyph({name, selected}: {name: typeof tabs[number]; selected: boolean}) {
  return <Svg width={21} height={21} viewBox="0 0 24 24" fill="none" stroke={selected ? accent : muted}
    strokeWidth={1.65} strokeLinecap="round" strokeLinejoin="round">
    {name === "Today" && <><Circle cx="12" cy="12" r="10"/><Path d="M12 6v6h4"/></>}
    {name === "Pending" && <Path d="M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8M3 3v5h5M12 7v5l4 2"/>}
    {name === "Draft" && <Path d="M5 2h10l4 4v16H5ZM14 2v5h5M9 11h6M9 15h6"/>}
  </Svg>;
}

function Button({label, onPress, disabled = false}: {label: string; onPress: () => void; disabled?: boolean}) {
  return <Pressable accessibilityRole="button" disabled={disabled} onPress={onPress}
    style={({pressed}) => [s.button, (disabled || pressed) && {opacity: 0.6}]}>
    <Text style={s.buttonText}>{label}</Text></Pressable>;
}

function Pair({onPair}: {onPair: (session: Session) => void}) {
  const [server, setServer] = useState(endpoint);
  const [token, setToken] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  async function connect() {
    setBusy(true);
    try {
      const connection = {server: server.trim().replace(/\/+$/, ""), token: token.trim()};
      if (!/^http:\/\/(127\.0\.0\.1|localhost|10\.0\.2\.2):\d+$/.test(connection.server)) {
        throw Error("Choose a loopback address and port for the local simulator.");
      }
      const result = await request(connection, "account");
      if (result.status !== 200) throw Error("Check your pairing token.");
      const paired = {...connection, ...result.data} as Session;
      await SecureStore.setItemAsync(sessionKey, JSON.stringify(paired));
      onPair(paired);
    } catch (e) { setError((e as Error).message); }
    finally { setBusy(false); }
  }
  return <ScrollView contentContainerStyle={s.content} keyboardShouldPersistTaps="handled">
    <Brand/>
    <Text style={s.title}>Connect to your firm</Text>
    <Text style={s.sub}>Pair your simulator with the local Rails server. Your pairing token is valid for 24 hours.</Text>
    <Text style={s.label}>Local server</Text>
    <TextInput style={s.input} accessibilityLabel="Server" value={server} autoCapitalize="none" onChangeText={setServer}/>
    <Text style={s.label}>Pairing token</Text>
    <TextInput style={s.input} accessibilityLabel="Pairing token" secureTextEntry placeholder="Paste your token" placeholderTextColor={muted}
      value={token} onChangeText={setToken} autoCapitalize="none" autoCorrect={false}/>
    <Button label={busy ? "Connecting…" : "Connect"} disabled={busy || !token.trim()} onPress={connect}/>
    {!!error && <Text style={s.warning}>{error}</Text>}
  </ScrollView>;
}

function Capture({account, leave, update}: {account: Session; leave: () => void; update: (s: Session) => void}) {
  const [tab, setTab] = useState<typeof tabs[number]>("Today");
  const [matter, setMatter] = useState(active(db, account)?.matter ?? account.matters[0].id);
  const [clock, setClock] = useState(Date.now());
  const [note, setNote] = useState("");
  const [error, setError] = useState("");
  const [draft, setDraft] = useState<Draft | null>(null);
  const [busy, setBusy] = useState(false);
  const [online, setOnline] = useState(true);
  const current = useRef(true);
  const working = useRef(false);
  const simulation = useMemo(() => __DEV__ ? simulator(db, owner(account)) : null, [account]);
  const controls = simulation?.state();
  const timer = active(db, account);
  const jobs = pending(db, account);
  const waitSeconds = Math.ceil((rateLimitUntil(db, account) - clock) / 1000);
  const recent = history(db, account, matter);
  const selected = account.matters.find(item => item.id === matter)!;
  const secs = timer ? Math.floor(clock / 1000) - timer.started : 0;

  async function refreshMatters() {
    if (working.current || controls?.offline || rateLimitUntil(db, account) > Date.now()) return;
    working.current = true;
    setBusy(true);
    try {
      const result = await request(account, "account");
      if (!current.current) return;
      if (result.status === 429) {
        deferAccount(db, account, deadline(result, Date.now(), 0));
        return;
      }
      if (result.status !== 200 || result.data.id !== account.id || result.data.workspace_id !== account.workspace_id ||
          !result.data.matters.some((m: Matter) => m.id === matter)) throw Error("Pair again to refresh matters.");
      const next = {...account, matters: result.data.matters};
      await SecureStore.setItemAsync(sessionKey, JSON.stringify(next));
      if (current.current) { setError(""); update(next); setTab("Today"); }
    } catch (e) {
      if (current.current) setError((e as Error).message);
    } finally {
      working.current = false;
      if (current.current) setBusy(false);
    }
  }

  async function upload() {
    if (working.current || !current.current || simulation?.state().offline || rateLimitUntil(db, account) > Date.now()) return;
    working.current = true;
    setBusy(true);
    try {
      await sync(db, account, body => {
        const post = () => request(account, "time_entries", body);
        return simulation ? simulation.send(post) : post();
      }, Date.now, () => current.current && !simulation?.state().offline);
      if (!current.current || simulation?.state().offline || rateLimitUntil(db, account) > Date.now()) return;
      const result = await request(account, "matters/" + matter + "/draft");
      if (result.status === 429) {
        deferAccount(db, account, deadline(result, Date.now(), 0));
        return;
      }
      if (result.status === 401) throw Error("Pair again to renew access. Pending entries are saved.");
      if (result.status !== 200) throw Error("Unable to load this draft.");
      setDraft(result.data);
      setError("");
      setOnline(true);
    } catch (e) {
      setOnline(false);
      setError((e as Error).message + " Local entries are safe.");
    } finally {
      working.current = false;
      if (current.current) { setBusy(false); setClock(Date.now()); }
    }
  }

  useEffect(() => {
    current.current = true;
    setDraft(null);
    void upload();
    const network = Network.addNetworkStateListener(state => {
      if (state.isConnected) void upload(); else setOnline(false);
    });
    const focus = AppState.addEventListener("change", state => { if (state === "active") void upload(); });
    const ticker = setInterval(() => {
      const now = Date.now();
      setClock(now);
      if (pending(db, account).some(j => j.state === "pending" && j.retry_at <= now)) void upload();
    }, 1000);
    return () => { current.current = false; clearInterval(ticker); network.remove(); focus.remove(); };
  }, [account, matter]);

  function toggle() {
    try {
      const now = Date.now();
      if (timer) {
        stop(db, account, now);
        setNote("");
        void upload();
      } else start(db, account, matter, Crypto.randomUUID(), note, now);
      setClock(now);
      setError("");
    } catch (e) { setError((e as Error).message); }
  }

  return <View style={{flex: 1}}>
    <ScrollView contentContainerStyle={s.content} keyboardShouldPersistTaps="handled">
      <View style={[s.row, {flexWrap: "wrap"}]}>
        <Brand/>
        <Pressable accessibilityRole="button" hitSlop={10} disabled={busy} onPress={leave}><Text style={s.link}>Switch account</Text></Pressable>
      </View>
      <Text style={s.sub}>{account.name} · {account.workspace} · {controls?.offline ? "Offline simulation" : busy ? "Syncing" : online ? "Connected" : "Offline"}</Text>
      <Text style={s.title}>{tab}</Text>
      {waitSeconds > 0 && <Text style={s.warning}>Server limit reached. Sync available in {waitSeconds}s. You can still log time.</Text>}
      {!!error && <Text style={s.warning}>{error}</Text>}
      {tab !== "Pending" && <Pressable style={s.matter} accessibilityRole="button"
        disabled={!!timer || busy || account.matters.length === 1}
        onPress={() => setMatter(account.matters[(account.matters.indexOf(selected) + 1) % account.matters.length].id)}>
        <Text style={s.sub}>{selected.client}</Text>
        <View style={s.row}><Text style={[s.strong, {flexShrink: 1}]}>{selected.name}</Text>
          {!timer && account.matters.length > 1 && <Text style={s.link}>Change</Text>}
        </View>
      </Pressable>}
      {tab === "Today" && <>
        <View style={s.hero}>
          <Text style={s.caption}>{timer ? timer.note : "Ready to record"}</Text>
          <Text style={s.total} adjustsFontSizeToFit numberOfLines={1}>{elapsed(Math.max(0, secs))}</Text>
          <Text style={s.caption}>{secs < 0 ? "Check your device clock." : timer ? "Recording on this device" : "Enter a description to start."}</Text>
        </View>
        {!timer && <TextInput style={s.input} placeholder="Work description" placeholderTextColor={muted} accessibilityLabel="Work description"
          maxLength={500} value={note} onChangeText={setNote}/>}
        <Button label={timer ? "Stop and save" : "Start timer"} onPress={toggle}
          disabled={timer ? secs < 1 : !note.trim()}/>
        <Text style={s.section}>Recent entries for this matter</Text>
        {!recent.length && <Text style={s.sub}>Time saved on this device will appear here.</Text>}
        {recent.map(item => <View key={item.uuid} style={s.panel}>
          <Text style={s.strong}>{item.note}</Text>
          <Text style={s.sub}>{elapsed(item.ended! - item.started)} · {item.synced ? "Synced" : "Pending"}</Text>
        </View>)}
      </>}
      {tab === "Pending" && <>
        <Text style={s.sub}>{jobs.length ? "Uploads retry after reconnect. Conflicts need review." : "All time entries are synced."}</Text>
        {jobs.map(job => <View key={job.uuid} style={s.panel}>
          <Text style={s.strong}>{JSON.parse(job.payload).note}</Text>
          <Text style={s.sub}>{job.state === "pending" ? "Pending" : job.state} · {job.attempts} {job.attempts === 1 ? "attempt" : "attempts"}</Text>
          <Text selectable style={s.sub}>{job.uuid}</Text>
          {!!job.message && <Text style={s.warning}>{job.message}</Text>}
          {job.state === "pending" && waitSeconds <= 0 && job.retry_at > clock && <Text style={s.sub}>Retry in {Math.ceil((job.retry_at - clock) / 1000)}s</Text>}
        </View>)}
        <Button label="Retry due uploads" onPress={upload} disabled={busy || !!controls?.offline || waitSeconds > 0}/>
        {simulation && controls && <View style={s.matter}>
          <Text style={s.strong}>Connection test</Text>
          <Text style={s.sub}>Simulator only. Dropping a reply pauses sync after the server saves the entry.</Text>
          <View style={s.row}>
            <Text style={s.sub}>Simulate offline</Text>
            <Switch accessibilityLabel="Simulate offline" disabled={busy} value={!!controls.offline}
              onValueChange={value => { simulation.disconnect(value); setClock(Date.now()); if (!value) void upload(); }}/>
          </View>
          <View style={s.row}>
            <Text style={s.sub}>Drop next reply</Text>
            <Switch accessibilityLabel="Drop next reply" disabled={busy} value={!!controls.lose_reply}
              onValueChange={value => { simulation.loseReply(value); setClock(Date.now()); }}/>
          </View>
        </View>}
        <Pressable accessibilityRole="button" disabled={busy || !!controls?.offline || waitSeconds > 0}
          onPress={refreshMatters}><Text style={s.link}>Refresh matters</Text></Pressable>
      </>}
      {tab === "Draft" && <>
        {draft ? <>
          <View style={s.hero}>
            <Text style={s.caption}>{online && !controls?.offline && waitSeconds <= 0 ? "Server draft" : "Last known draft"} · {draft.currency}</Text>
            <Text style={s.total} adjustsFontSizeToFit numberOfLines={1}>{amount(draft.total_cents)}</Text>
            <Text style={s.caption}>{draft.provisional ? "Provisional · review required" : "No pending reviews"}</Text>
          </View>
          {draft.entries.map(entry => <View style={s.panel} key={entry.id}>
            <Text style={s.strong}>{entry.note}</Text>
            <Text style={s.sub}>{amount(entry.amount_cents)} · {entry.included ? "Included" : "Excluded"}</Text>
          </View>)}
          {!!simulation && <Text style={s.sub}>{draft.entries.length} saved · {draft.audit_events.filter(event => event.event_type === "entry_created").length} creation {draft.entries.length === 1 ? "event" : "events"}</Text>}
        </> : <Text style={s.sub}>Connect to load the server draft.</Text>}
        <Button label="Refresh draft" onPress={upload} disabled={busy || !!controls?.offline || waitSeconds > 0}/>
      </>}
    </ScrollView>
    <View style={s.tabs}>{tabs.map(name => <Pressable key={name} style={[s.tab, tab === name && s.current]} accessibilityRole="tab"
      accessibilityState={{selected: tab === name}} onPress={() => { setTab(name); if (name === "Draft") void upload(); }}>
      <TabGlyph name={name} selected={tab === name}/>
      <Text style={[name === tab ? s.link : s.sub, s.tabText]}>{name}{name === "Pending" && jobs.length > 0 ? " (" + jobs.length + ")" : ""}</Text>
    </Pressable>)}</View>
  </View>;
}

export default function App() {
  const [fontsReady, fontError] = useFonts({
    Inter: require("./assets/Inter_400Regular.ttf"),
    InterMedium: require("./assets/Inter_600SemiBold.ttf"),
    Newsreader: require("./assets/Newsreader_500Medium.ttf")
  });
  const [session, setSession] = useState<Session | null>(() => JSON.parse(SecureStore.getItem(sessionKey) ?? "null"));
  function leave() {
    setSession(null);
    void SecureStore.deleteItemAsync(sessionKey);
  }
  if (!fontsReady && !fontError) return null;
  return <SafeAreaProvider><SafeAreaView style={{flex: 1, backgroundColor: "white"}}>
    {session ? <Capture key={owner(session)} account={session} leave={leave} update={setSession}/> : <Pair onPair={setSession}/>}
  </SafeAreaView></SafeAreaProvider>;
}

const s = StyleSheet.create({
  content: {padding: 22, gap: 16, paddingBottom: 52, width: "100%", maxWidth: 660, alignSelf: "center"},
  brandRow: {flexDirection: "row", alignItems: "center", gap: 8},
  brand: {fontFamily: "Newsreader", fontSize: 26, letterSpacing: -1, color: navy, paddingTop: 5},
  row: {flexDirection: "row", alignItems: "center", justifyContent: "space-between", gap: 10},
  title: {fontFamily: "Newsreader", fontSize: 38, letterSpacing: -1.25, color: navy, marginTop: 14},
  matter: {backgroundColor: "#f5f8fc", padding: 16, borderRadius: 9, gap: 5, borderWidth: 1, borderColor: line},
  hero: {alignItems: "center", paddingVertical: 18, gap: 8},
  label: {fontSize: 14, color: ink, fontFamily: "InterMedium", marginTop: 8, marginBottom: -8},
  panel: {paddingBottom: 14, borderBottomWidth: 1, borderColor: line, gap: 5},
  section: {fontFamily: "InterMedium", fontSize: 17, color: ink, letterSpacing: -.4, marginTop: 16},
  strong: {fontFamily: "InterMedium", fontSize: 15, color: ink, letterSpacing: -.25},
  total: {fontFamily: "InterMedium", fontSize: 52, letterSpacing: -2, color: navy, fontVariant: ["tabular-nums"]},
  caption: {fontFamily: "Inter", color: muted, fontSize: 13, textAlign: "center"},
  sub: {fontFamily: "Inter", color: "#52627a", fontSize: 13, lineHeight: 20},
  link: {fontFamily: "InterMedium", fontSize: 13, color: "#005da9"},
  input: {fontFamily: "Inter", fontSize: 16, color: ink, borderWidth: 1, borderColor: "#cbd5e2", backgroundColor: "#fff", padding: 14, borderRadius: 8},
  warning: {fontFamily: "Inter", color: "#995913", fontSize: 14, lineHeight: 21},
  button: {backgroundColor: accent, borderRadius: 8, padding: 15, alignItems: "center"},
  buttonText: {fontFamily: "InterMedium", color: "white", fontSize: 15},
  tabs: {flexDirection: "row", backgroundColor: "#f5f8fc", borderTopColor: line, borderTopWidth: 1},
  tab: {flex: 1, alignItems: "center", gap: 5, paddingVertical: 11, borderTopWidth: 2, borderColor: "transparent"},
  tabText: {fontSize: 12, lineHeight: 17},
  current: {borderTopColor: accent}
});

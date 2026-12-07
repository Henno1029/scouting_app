// Troop Manager's AI helper. It runs on the troop's own computer, next to
// Ollama, so phones and other computers can use that computer's GPU.
//
// How it works: a phone leaves a request in the troop's own Firebase
// (troops/{troopId}/aiJobs). This helper picks it up, runs it on this
// computer's local Ollama, and writes the answer back. Scout data only ever
// goes between the troop's Firebase and this computer: never to any AI
// service on the internet. firestore.rules lets only the helper an Admin
// chose read the requests, and each person read only their own answers.
//
// Start it with start_ai_helper.bat. The first time, it asks for the
// troop's join code, makes its own account, and joins the troop as
// "AI helper (this computer's name)". An Admin then picks it on the Troop
// Members page in the app.

import { randomBytes } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { homedir, hostname } from 'node:os';
import { join } from 'node:path';
import readline from 'node:readline/promises';

import { initializeApp } from 'firebase/app';
import {
  connectAuthEmulator,
  createUserWithEmailAndPassword,
  getAuth,
  signInWithEmailAndPassword,
  updateProfile,
} from 'firebase/auth';
import {
  collection,
  connectFirestoreEmulator,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  getFirestore,
  onSnapshot,
  query,
  serverTimestamp,
  setDoc,
  updateDoc,
  where,
} from 'firebase/firestore';

// The troop's Firebase project, the same one the app uses. These values are
// public; firestore.rules is what keeps the data safe.
const firebaseConfig = {
  apiKey: 'AIzaSyCLwActjpaqFJW5BR3W5mLZuSKVKWKV6Qg',
  appId: '1:435047719856:web:308e2c9abd1a95d3c4ac75',
  messagingSenderId: '435047719856',
  projectId: 'troop-manager-welle',
  authDomain: 'troop-manager-welle.firebaseapp.com',
  storageBucket: 'troop-manager-welle.firebasestorage.app',
};

// Only this computer's own Ollama, and only these two kinds of request.
const OLLAMA = 'http://127.0.0.1:11434';
const ALLOWED_PATHS = new Set(['/api/generate', '/api/chat']);

const HEARTBEAT_MS = 30 * 1000;
const KEEP_ANSWERS_DAYS = 30;

// For testing on the local Firebase emulators only: TROOP_AI_EMULATOR=1
// uses them and a made-up project instead of the troop's real one.
const testing = process.env.TROOP_AI_EMULATOR === '1';
if (testing) firebaseConfig.projectId = 'demo-troop-manager';

const folder =
  process.env.TROOP_AI_FOLDER ??
  join(process.env.APPDATA ?? join(homedir(), '.config'), 'TroopManagerAI');
const accountFile = join(folder, 'account.json');
const helperName = `AI helper (${hostname()})`;

const app = initializeApp(firebaseConfig);
const auth = getAuth(app);
const db = getFirestore(app);
if (testing) {
  connectAuthEmulator(auth, 'http://127.0.0.1:9099', { disableWarnings: true });
  connectFirestoreEmulator(db, '127.0.0.1', 8085);
}

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const log = (message) =>
  console.log(`[${new Date().toLocaleTimeString()}] ${message}`);

/// First run: makes the helper's own account and joins the troop.
async function setUp() {
  console.log('');
  console.log('Setting up the Troop Manager AI helper on this computer.');
  console.log('You need the troop join code. In the app, open Troop Account');
  console.log('(the cloud button on the home page) to see it.');
  console.log('');
  const input = readline.createInterface({ input: process.stdin, output: process.stdout });
  const code = (await input.question('Troop join code: ')).trim().toUpperCase().replace(/\s/g, '');
  input.close();
  if (!code) throw new Error('No join code was typed.');

  // An account just for the helper, with a long random password kept on
  // this computer only.
  const email = `ai-helper-${randomBytes(6).toString('hex')}@example.com`;
  const password = randomBytes(24).toString('base64url');
  const { user } = await createUserWithEmailAndPassword(auth, email, password);
  await updateProfile(user, { displayName: helperName });

  const lookup = await getDoc(doc(db, 'joinCodes', code));
  if (!lookup.exists()) {
    await user.delete();
    throw new Error("That join code wasn't found. Check it and start the helper again.");
  }
  const troopId = lookup.data().troopId;
  await setDoc(doc(db, 'troops', troopId, 'members', user.uid), {
    name: helperName,
    email,
    role: 'viewer',
    joinCode: code,
    joinedAt: serverTimestamp(),
  });
  await setDoc(doc(db, 'users', user.uid), { troopId });

  mkdirSync(folder, { recursive: true });
  writeFileSync(accountFile, JSON.stringify({ email, password, troopId }, null, 2), {
    mode: 0o600,
  });
  console.log('');
  console.log(`Joined the troop as "${helperName}".`);
  return { email, password, troopId };
}

/// True if this computer's Ollama answers.
async function ollamaRunning() {
  try {
    const response = await fetch(`${OLLAMA}/api/tags`, { signal: AbortSignal.timeout(5000) });
    return response.ok;
  } catch {
    return false;
  }
}

async function main() {
  const account = existsSync(accountFile)
    ? JSON.parse(readFileSync(accountFile, 'utf8'))
    : await setUp();
  if (!auth.currentUser) {
    await signInWithEmailAndPassword(auth, account.email, account.password);
  }
  const uid = auth.currentUser.uid;
  const troop = doc(db, 'troops', account.troopId);
  const jobs = collection(troop, 'aiJobs');
  const status = doc(troop, 'aiStatus', 'helper');

  const approved = async () => {
    try {
      return (await getDoc(troop)).data()?.aiHelper === uid;
    } catch {
      // Refused: this account was removed from the troop.
      return false;
    }
  };

  if (!(await approved())) {
    log('Waiting for an Admin to pick this computer.');
    log(`In the app: Troop Members, then "Use ${helperName} to answer".`);
    while (!(await approved())) await sleep(20 * 1000);
  }
  log('Approved. Answering questions for the troop.');

  // Says "on" every 30 seconds, but only while Ollama is running, so phones
  // offer to queue questions when it isn't.
  let ollamaUp = await ollamaRunning();
  if (!ollamaUp) log("Ollama isn't running. Start Ollama and questions will be answered.");
  const beat = async () => {
    const up = await ollamaRunning();
    if (up !== ollamaUp) log(up ? 'Ollama is running again.' : "Ollama stopped. Waiting for it.");
    ollamaUp = up;
    if (!up) return;
    try {
      await setDoc(status, { lastSeen: serverTimestamp(), name: helperName });
    } catch {
      if (!(await approved())) {
        log('This computer is no longer the troop AI helper. Stopping.');
        process.exit(0);
      }
    }
  };
  await beat();
  setInterval(beat, HEARTBEAT_MS);

  // Requests left working when the helper last stopped go back in line.
  for (const left of (await getDocs(query(jobs, where('status', '==', 'working')))).docs) {
    await updateDoc(left.ref, { status: 'waiting' }).catch(() => {});
  }

  // One request at a time, oldest first.
  const line = new Set();
  let busy = false;
  const next = async () => {
    if (busy) return;
    busy = true;
    try {
      while (line.size > 0) {
        if (!ollamaUp) {
          await sleep(HEARTBEAT_MS);
          continue;
        }
        const [id] = line;
        line.delete(id);
        await answer(doc(jobs, id));
      }
    } finally {
      busy = false;
    }
  };

  const answer = async (ref) => {
    const snapshot = await getDoc(ref).catch(() => null);
    if (!snapshot?.exists() || snapshot.data().status !== 'waiting') return;
    const job = snapshot.data();
    let request;
    try {
      request = JSON.parse(job.request);
    } catch {
      request = null;
    }
    if (!request || !ALLOWED_PATHS.has(request.path) || typeof request.body !== 'object') {
      await updateDoc(ref, {
        status: 'failed',
        answer: "That wasn't a request the helper can run.",
        answeredAt: serverTimestamp(),
        request: '',
      });
      return;
    }
    await updateDoc(ref, { status: 'working' });
    const started = Date.now();
    try {
      const response = await fetch(`${OLLAMA}${request.path}`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ ...request.body, stream: false }),
        signal: AbortSignal.timeout(10 * 60 * 1000),
      });
      if (!response.ok) {
        throw new Error(`Ollama said ${response.status}: ${(await response.text()).slice(0, 300)}`);
      }
      const reply = await response.json();
      const text = String(reply.response ?? reply.message?.content ?? '').trim();
      await updateDoc(ref, {
        status: 'done',
        answer: text.slice(0, 100000),
        answeredAt: serverTimestamp(),
        // The request held troop data; it isn't needed any more.
        request: '',
      });
      // What was asked stays private: only that one was answered.
      log(`Answered a ${{ ask: 'question', scan: 'meal worksheet', signin: 'sign-in sheet', slip: 'permission slip', skit: 'skit' }[job.kind] ?? 'sorting request'} in ${Math.round((Date.now() - started) / 1000)} seconds.`);
    } catch (error) {
      if (!(await ollamaRunning())) {
        // Ollama went away: put it back in line for when it returns.
        ollamaUp = false;
        await updateDoc(ref, { status: 'waiting' }).catch(() => {});
        log("Ollama isn't running. The request will wait for it.");
        return;
      }
      await updateDoc(ref, {
        status: 'failed',
        answer: String(error?.message ?? error).slice(0, 500),
        answeredAt: serverTimestamp(),
        request: '',
      });
      log('A request failed; the person who asked was told.');
    }
  };

  onSnapshot(
    query(jobs, where('status', '==', 'waiting')),
    (snapshot) => {
      const waiting = snapshot.docs
        .map((d) => ({ id: d.id, at: d.data().askedAt?.toMillis?.() ?? Date.now() }))
        .sort((a, b) => a.at - b.at);
      for (const { id } of waiting) line.add(id);
      next();
    },
    (error) => log(`Lost touch with the troop's Firebase: ${error.code ?? error.message}. Retrying.`),
  );

  // Old answers are deleted after a month.
  const tidy = async () => {
    const cutoff = Date.now() - KEEP_ANSWERS_DAYS * 24 * 60 * 60 * 1000;
    try {
      const old = await getDocs(query(jobs, where('status', 'in', ['done', 'failed'])));
      for (const d of old.docs) {
        const at = d.data().answeredAt?.toMillis?.();
        if (at && at < cutoff) await deleteDoc(d.ref);
      }
    } catch {
      // Tried again next time.
    }
  };
  await tidy();
  setInterval(tidy, 6 * 60 * 60 * 1000);
}

main().catch((error) => {
  console.error('');
  console.error(`The AI helper stopped: ${error?.message ?? error}`);
  process.exit(1);
});

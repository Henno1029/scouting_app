// Checks firestore.rules on the local emulator: troop data stays with the
// troop's members, and only Editors and Admins can change it.
// Run with: npm test (needs Java and the Firebase CLI).
import { readFileSync } from 'node:fs';
import { after, before, beforeEach, describe, it } from 'node:test';

import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import { deleteDoc, doc, getDoc, getDocs, collection, query, where, setDoc, updateDoc } from 'firebase/firestore';

let env;
const CODE = 'JOINCODE1';

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-troop-manager',
    firestore: { rules: readFileSync('../firestore.rules', 'utf8'), host: '127.0.0.1', port: 8085 },
  });
});

after(async () => env.cleanup());

/// A troop with an Admin (leader), an Editor, a Viewer, and some data.
beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (context) => {
    const db = context.firestore();
    await setDoc(doc(db, 'troops/t1'), { name: 'Troop 1', joinCode: CODE, createdBy: 'leader' });
    await setDoc(doc(db, 'joinCodes', CODE), { troopId: 't1' });
    await setDoc(doc(db, 'troops/t1/members/leader'), { role: 'admin' });
    await setDoc(doc(db, 'troops/t1/members/helper'), { role: 'editor' });
    await setDoc(doc(db, 'troops/t1/members/parent'), { role: 'viewer' });
    await setDoc(doc(db, 'troops/t1/data/scouts'), { version: 1, parts: 1 });
    await setDoc(doc(db, 'troops/t1/data/scouts/parts/0'), { version: 1, text: '[]' });
    for (const uid of ['parent', 'sam', 'claims', 'newbie']) {
      await setDoc(doc(db, `troops/t1/family/${uid}`), { version: 1, parts: 1 });
      await setDoc(doc(db, `troops/t1/family/${uid}/parts/0`), { version: 1, text: '{}' });
    }
    await setDoc(doc(db, 'troops/t1/roster/names'), { names: ['Sam'] });
  });
});

const as = (uid) => env.authenticatedContext(uid).firestore();
const nobody = () => env.unauthenticatedContext().firestore();

describe('reading troop data', () => {
  it('Editors, Admins and confirmed leaders read everything', async () => {
    await env.withSecurityRulesDisabled(async (context) => {
      await setDoc(doc(context.firestore(), 'troops/t1/members/sm'),
        { role: 'viewer', relation: 'leader', scouts: [], approved: true });
    });
    for (const uid of ['leader', 'helper', 'sm']) {
      await assertSucceeds(getDoc(doc(as(uid), 'troops/t1/data/scouts/parts/0')));
      await assertSucceeds(getDocs(collection(as(uid), 'troops/t1/members')));
      await assertSucceeds(getDoc(doc(as(uid), 'troops/t1/family/parent/parts/0')));
    }
  });

  it('parents, Scouts and unconfirmed leaders see only their own copy', async () => {
    await env.withSecurityRulesDisabled(async (context) => {
      const db = context.firestore();
      await updateDoc(doc(db, 'troops/t1/members/parent'), { relation: 'parent', scouts: ['Sam'] });
      await setDoc(doc(db, 'troops/t1/members/sam'), { role: 'viewer', relation: 'scout', scouts: ['Sam'] });
      await setDoc(doc(db, 'troops/t1/members/claims'), { role: 'viewer', relation: 'leader', scouts: [] });
      await setDoc(doc(db, 'troops/t1/members/newbie'), { role: 'viewer' });
    });
    for (const uid of ['parent', 'sam', 'claims', 'newbie']) {
      // Not the troop's whole copy, nor the member list.
      await assertFails(getDoc(doc(as(uid), 'troops/t1/data/scouts')));
      await assertFails(getDoc(doc(as(uid), 'troops/t1/data/scouts/parts/0')));
      await assertFails(getDocs(collection(as(uid), 'troops/t1/data')));
      await assertFails(getDocs(collection(as(uid), 'troops/t1/members')));
      await assertFails(getDoc(doc(as(uid), 'troops/t1/members/leader')));
      // Their own record and copy, and the names to pick from.
      await assertSucceeds(getDoc(doc(as(uid), `troops/t1/members/${uid}`)));
      await assertSucceeds(getDoc(doc(as(uid), `troops/t1/family/${uid}`)));
      await assertSucceeds(getDoc(doc(as(uid), `troops/t1/family/${uid}/parts/0`)));
      await assertSucceeds(getDoc(doc(as(uid), 'troops/t1/roster/names')));
    }
    // Never another family's copy.
    await assertFails(getDoc(doc(as('sam'), 'troops/t1/family/parent')));
    await assertFails(getDoc(doc(as('sam'), 'troops/t1/family/parent/parts/0')));
    await assertFails(getDocs(collection(as('sam'), 'troops/t1/family')));
    // Outsiders see none of it.
    await assertFails(getDoc(doc(as('stranger'), 'troops/t1/family/parent/parts/0')));
    await assertFails(getDoc(doc(as('stranger'), 'troops/t1/roster/names')));
  });

  it('only Editors and Admins write the family copies and the names', async () => {
    const copy = { version: 2, text: '{}' };
    await assertSucceeds(setDoc(doc(as('helper'), 'troops/t1/family/parent/parts/0'), copy));
    await assertSucceeds(setDoc(doc(as('leader'), 'troops/t1/roster/names'), { names: ['Sam'] }));
    await assertFails(setDoc(doc(as('parent'), 'troops/t1/family/parent/parts/0'), copy));
    await assertFails(setDoc(doc(as('parent'), 'troops/t1/family/parent'), { version: 2, parts: 1 }));
    await assertFails(setDoc(doc(as('parent'), 'troops/t1/roster/names'), { names: ['Me'] }));
  });

  it('only an Admin confirms a leader', async () => {
    const mine = () => doc(as('parent'), 'troops/t1/members/parent');
    await assertFails(updateDoc(mine(), { relation: 'leader', scouts: [], approved: true }));
    await assertSucceeds(updateDoc(mine(), { relation: 'leader', scouts: [] }));
    await assertFails(getDoc(doc(as('parent'), 'troops/t1/data/scouts/parts/0')));
    await assertFails(updateDoc(doc(as('helper'), 'troops/t1/members/parent'), { approved: true }));
    await assertSucceeds(updateDoc(doc(as('leader'), 'troops/t1/members/parent'), { approved: true }));
    await assertSucceeds(getDoc(doc(as('parent'), 'troops/t1/data/scouts/parts/0')));
    // Nor can someone join already confirmed.
    await assertFails(setDoc(doc(as('joiner'), 'troops/t1/members/joiner'),
      { role: 'viewer', joinCode: CODE, relation: 'leader', scouts: [], approved: true }));
  });

  it('outsiders and signed-out visitors cannot', async () => {
    await assertFails(getDoc(doc(as('stranger'), 'troops/t1')));
    await assertFails(getDoc(doc(as('stranger'), 'troops/t1/data/scouts')));
    await assertFails(getDoc(doc(as('stranger'), 'troops/t1/data/scouts/parts/0')));
    await assertFails(getDocs(collection(as('stranger'), 'troops/t1/members')));
    await assertFails(getDoc(doc(nobody(), 'troops/t1/data/scouts/parts/0')));
  });
});

describe('changing troop data', () => {
  it('Editors and Admins can', async () => {
    await assertSucceeds(setDoc(doc(as('helper'), 'troops/t1/data/events'), { version: 1, parts: 0 }));
    await assertSucceeds(setDoc(doc(as('leader'), 'troops/t1/data/scouts/parts/0'), { version: 2, text: '[1]' }));
  });

  it('Viewers and outsiders cannot', async () => {
    await assertFails(setDoc(doc(as('parent'), 'troops/t1/data/scouts/parts/0'), { version: 2, text: 'x' }));
    await assertFails(deleteDoc(doc(as('parent'), 'troops/t1/data/scouts')));
    await assertFails(setDoc(doc(as('stranger'), 'troops/t1/data/scouts'), { version: 9 }));
  });
});

describe('joining and roles', () => {
  it('the right join code makes you a Viewer', async () => {
    await assertSucceeds(getDoc(doc(as('newbie'), 'joinCodes', CODE)));
    await assertSucceeds(setDoc(doc(as('newbie'), 'troops/t1/members/newbie'), { role: 'viewer', joinCode: CODE }));
    // Until a leader confirms who they are, only their own copy.
    await assertFails(getDoc(doc(as('newbie'), 'troops/t1/data/scouts/parts/0')));
    await assertSucceeds(getDoc(doc(as('newbie'), 'troops/t1/family/newbie/parts/0')));
  });

  it('a wrong code, a higher role, or someone else\'s account is refused', async () => {
    await assertFails(setDoc(doc(as('newbie'), 'troops/t1/members/newbie'), { role: 'viewer', joinCode: 'WRONGCODE' }));
    await assertFails(setDoc(doc(as('newbie'), 'troops/t1/members/newbie'), { role: 'admin', joinCode: CODE }));
    await assertFails(setDoc(doc(as('newbie'), 'troops/t1/members/newbie'), { role: 'editor', joinCode: CODE }));
    await assertFails(setDoc(doc(as('newbie'), 'troops/t1/members/someoneelse'), { role: 'viewer', joinCode: CODE }));
  });

  it('nobody can list join codes', async () => {
    await assertFails(getDocs(collection(as('newbie'), 'joinCodes')));
  });

  it('only Admins set troop positions, and only short ones', async () => {
    await assertSucceeds(updateDoc(doc(as('leader'), 'troops/t1/members/helper'), { position: 'Assistant Scoutmaster' }));
    await assertFails(updateDoc(doc(as('helper'), 'troops/t1/members/helper'), { position: 'Scoutmaster' }));
    await assertFails(updateDoc(doc(as('leader'), 'troops/t1/members/helper'), { position: 'x'.repeat(61) }));
  });

  it('members say once whether they are a parent, a Scout or a leader', async () => {
    const mine = () => doc(as('parent'), 'troops/t1/members/parent');
    // Not a valid choice: a Scout is one Scout, a parent has some, a leader none.
    await assertFails(updateDoc(mine(), { relation: 'scout', scouts: ['Sam', 'Alex'] }));
    await assertFails(updateDoc(mine(), { relation: 'parent', scouts: [] }));
    await assertFails(updateDoc(mine(), { relation: 'leader', scouts: ['Sam'] }));
    await assertFails(updateDoc(mine(), { relation: 'grandparent', scouts: ['Sam'] }));
    await assertFails(updateDoc(mine(), { relation: 'parent', scouts: Array(11).fill('Sam') }));
    // Not sneaking in a role or position with it.
    await assertFails(updateDoc(mine(), { relation: 'parent', scouts: ['Sam'], role: 'editor' }));
    await assertFails(updateDoc(mine(), { relation: 'parent', scouts: ['Sam'], position: 'Scoutmaster' }));
    // Not for someone else.
    await assertFails(updateDoc(doc(as('helper'), 'troops/t1/members/parent'), { relation: 'parent', scouts: ['Sam'] }));
    await assertSucceeds(updateDoc(mine(), { relation: 'parent', scouts: ['Sam', 'Alex'] }));
    // Only once: after that, an Admin changes it.
    await assertFails(updateDoc(mine(), { relation: 'scout', scouts: ['Sam'] }));
    await assertSucceeds(updateDoc(doc(as('leader'), 'troops/t1/members/parent'), { relation: 'scout', scouts: ['Sam'] }));
    await assertFails(updateDoc(doc(as('leader'), 'troops/t1/members/parent'), { relation: 'scout', scouts: [] }));
  });

  it('only Admins change roles', async () => {
    await assertSucceeds(updateDoc(doc(as('leader'), 'troops/t1/members/parent'), { role: 'editor' }));
    await assertFails(updateDoc(doc(as('helper'), 'troops/t1/members/parent'), { role: 'admin' }));
    await assertFails(updateDoc(doc(as('parent'), 'troops/t1/members/parent'), { role: 'admin' }));
    await assertFails(updateDoc(doc(as('leader'), 'troops/t1/members/parent'), { role: 'owner' }));
  });

  it('a removed member can still see their own record is gone, and nothing else', async () => {
    await env.withSecurityRulesDisabled(async (context) => {
      await deleteDoc(doc(context.firestore(), 'troops/t1/members/parent'));
    });
    await assertSucceeds(getDoc(doc(as('parent'), 'troops/t1/members/parent')));
    await assertFails(getDoc(doc(as('parent'), 'troops/t1/members/leader')));
    await assertFails(getDoc(doc(as('parent'), 'troops/t1/data/scouts/parts/0')));
    await assertFails(getDoc(doc(as('stranger'), 'troops/t1/members/parent')));
  });

  it('members can leave, and Admins can remove them', async () => {
    await assertSucceeds(deleteDoc(doc(as('parent'), 'troops/t1/members/parent')));
    await assertSucceeds(deleteDoc(doc(as('leader'), 'troops/t1/members/helper')));
    await assertFails(deleteDoc(doc(as('stranger'), 'troops/t1/members/leader')));
  });
});

describe('creating a troop', () => {
  it('the creator becomes its first Admin', async () => {
    const db = as('founder');
    await assertSucceeds(setDoc(doc(db, 'troops/t2'), { name: 'Troop 2', joinCode: 'NEWCODE22', createdBy: 'founder' }));
    await assertSucceeds(setDoc(doc(db, 'troops/t2/members/founder'), { role: 'admin' }));
    await assertSucceeds(setDoc(doc(db, 'joinCodes/NEWCODE22'), { troopId: 't2' }));
    await assertSucceeds(setDoc(doc(db, 'users/founder'), { troopId: 't2' }));
  });

  it('nobody can make themselves Admin of a troop they did not create', async () => {
    await assertFails(setDoc(doc(as('sneaky'), 'troops/t1/members/sneaky'), { role: 'admin' }));
  });

  it('nobody can claim a troop for someone else or with a short code', async () => {
    await assertFails(setDoc(doc(as('founder'), 'troops/t3'), { joinCode: 'NEWCODE33', createdBy: 'other' }));
    await assertFails(setDoc(doc(as('founder'), 'troops/t3'), { joinCode: 'ABC', createdBy: 'founder' }));
  });

  it('nobody can point a join code at someone else\'s troop', async () => {
    await assertFails(setDoc(doc(as('sneaky'), 'joinCodes/HIJACK123'), { troopId: 't1' }));
  });

  it('accounts only see their own troop link', async () => {
    await assertFails(getDoc(doc(as('sneaky'), 'users/leader')));
  });
});

describe('the AI helper on the troop computer', () => {
  const job = (askedBy, kind = 'ask') => ({
    kind, label: 'Who needs Swimming?', request: '{}', askedBy,
    askedAt: new Date(), status: 'waiting', seen: false,
  });

  beforeEach(async () => {
    await env.withSecurityRulesDisabled(async (context) => {
      const db = context.firestore();
      await setDoc(doc(db, 'troops/t1/members/computer'), { role: 'viewer' });
      await updateDoc(doc(db, 'troops/t1'), { aiHelper: 'computer' });
      await setDoc(doc(db, 'troops/t1/aiJobs/j1'), job('parent'));
    });
  });

  it('anyone in the troop can ask a question, even a Viewer', async () => {
    await assertSucceeds(setDoc(doc(as('parent'), 'troops/t1/aiJobs/j2'), job('parent')));
    await assertFails(setDoc(doc(as('stranger'), 'troops/t1/aiJobs/j3'), job('stranger')));
  });

  it('only Editors and Admins can ask for sorting', async () => {
    await assertFails(setDoc(doc(as('parent'), 'troops/t1/aiJobs/j2'), job('parent', 'types')));
    await assertSucceeds(setDoc(doc(as('helper'), 'troops/t1/aiJobs/j2'), job('helper', 'types')));
    await assertFails(setDoc(doc(as('helper'), 'troops/t1/aiJobs/j3'), job('helper', 'other')));
  });

  it('only Editors and Admins can send a meal worksheet to be read', async () => {
    await assertFails(setDoc(doc(as('parent'), 'troops/t1/aiJobs/j2'), job('parent', 'scan')));
    await assertSucceeds(setDoc(doc(as('helper'), 'troops/t1/aiJobs/j2'), job('helper', 'scan')));
  });

  it('only Editors and Admins can send a sign-in sheet to be read', async () => {
    await assertFails(setDoc(doc(as('parent'), 'troops/t1/aiJobs/j2'), job('parent', 'signin')));
    await assertSucceeds(setDoc(doc(as('helper'), 'troops/t1/aiJobs/j2'), job('helper', 'signin')));
  });

  it('only Editors and Admins can send a permission slip to be read', async () => {
    await assertFails(setDoc(doc(as('parent'), 'troops/t1/aiJobs/j2'), job('parent', 'slip')));
    await assertSucceeds(setDoc(doc(as('helper'), 'troops/t1/aiJobs/j2'), job('helper', 'slip')));
  });

  it('only Editors and Admins can ask for a campfire skit', async () => {
    await assertFails(setDoc(doc(as('parent'), 'troops/t1/aiJobs/j2'), job('parent', 'skit')));
    await assertSucceeds(setDoc(doc(as('helper'), 'troops/t1/aiJobs/j2'), job('helper', 'skit')));
  });

  it('nobody can ask in someone else\'s name or with an answer filled in', async () => {
    await assertFails(setDoc(doc(as('parent'), 'troops/t1/aiJobs/j2'), job('leader')));
    await assertFails(setDoc(doc(as('parent'), 'troops/t1/aiJobs/j2'), { ...job('parent'), answer: 'made up' }));
    await assertFails(setDoc(doc(as('parent'), 'troops/t1/aiJobs/j2'), { ...job('parent'), status: 'done' }));
  });

  it('people see only their own questions; the helper sees all of them', async () => {
    await assertSucceeds(getDoc(doc(as('parent'), 'troops/t1/aiJobs/j1')));
    await assertFails(getDoc(doc(as('leader'), 'troops/t1/aiJobs/j1')));
    await assertSucceeds(getDocs(query(collection(as('parent'), 'troops/t1/aiJobs'), where('askedBy', '==', 'parent'))));
    await assertFails(getDocs(collection(as('leader'), 'troops/t1/aiJobs')));
    await assertSucceeds(getDocs(query(collection(as('computer'), 'troops/t1/aiJobs'), where('status', '==', 'waiting'))));
  });

  it('only the helper answers', async () => {
    const answer = { status: 'done', answer: 'Alex and Sam', answeredAt: new Date(), request: '' };
    await assertFails(updateDoc(doc(as('parent'), 'troops/t1/aiJobs/j1'), answer));
    await assertFails(updateDoc(doc(as('leader'), 'troops/t1/aiJobs/j1'), answer));
    await assertSucceeds(updateDoc(doc(as('computer'), 'troops/t1/aiJobs/j1'), answer));
    await assertFails(updateDoc(doc(as('computer'), 'troops/t1/aiJobs/j1'), { askedBy: 'computer' }));
  });

  it('the asker can only mark the answer as seen', async () => {
    await assertSucceeds(updateDoc(doc(as('parent'), 'troops/t1/aiJobs/j1'), { seen: true }));
    await assertFails(updateDoc(doc(as('parent'), 'troops/t1/aiJobs/j1'), { status: 'done' }));
  });

  it('only the chosen helper says it is on, and only Admins choose it', async () => {
    await assertSucceeds(setDoc(doc(as('computer'), 'troops/t1/aiStatus/helper'), { lastSeen: new Date() }));
    await assertFails(setDoc(doc(as('parent'), 'troops/t1/aiStatus/helper'), { lastSeen: new Date() }));
    await assertFails(setDoc(doc(as('computer'), 'troops/t1/aiStatus/other'), { lastSeen: new Date() }));
    await assertSucceeds(getDoc(doc(as('parent'), 'troops/t1/aiStatus/helper')));
    await assertFails(getDoc(doc(as('stranger'), 'troops/t1/aiStatus/helper')));
    await assertFails(updateDoc(doc(as('computer'), 'troops/t1'), { aiHelper: 'computer' }));
    await assertFails(updateDoc(doc(as('helper'), 'troops/t1'), { aiHelper: 'helper' }));
    await assertSucceeds(updateDoc(doc(as('leader'), 'troops/t1'), { aiHelper: 'parent' }));
  });

  it('a helper removed from the troop can no longer answer', async () => {
    await env.withSecurityRulesDisabled(async (context) => {
      await deleteDoc(doc(context.firestore(), 'troops/t1/members/computer'));
    });
    await assertFails(getDocs(query(collection(as('computer'), 'troops/t1/aiJobs'), where('status', '==', 'waiting'))));
    await assertFails(setDoc(doc(as('computer'), 'troops/t1/aiStatus/helper'), { lastSeen: new Date() }));
  });
});

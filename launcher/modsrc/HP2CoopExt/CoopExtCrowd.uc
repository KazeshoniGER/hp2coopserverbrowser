//================================================================================
// CoopExtCrowd - the people and animals that walk about, the same in both games.
//
// Both games walk them along the same path by themselves. The host says one
// after the other where each is; the guest's catches up by a few steps, or
// goes to the same part of the path. Those from a generator are chosen by the
// host's alone; the guest's stands still, and the same ones are made
// (CoopCrowdMaker) and removed there. All of it are the game's own classes,
// led from here: a replaced class with states of its own could not be loaded
// from the saves of an older version.
//   CN|who|kind|x|y|z|point of the path|share of the way
//   CG|generator|places in use (bits)
//   CB|who|line     one of them was run into and says this
//   CP|who          a pig of the Extended Mod was hit and stands stunned
// who: the name, or generator:place for a generated one. Nothing here makes
// anything the guest's own map does not make at that generator.
//================================================================================

class CoopExtCrowd extends Object;

const MAX_WALKERS = 256;
const LIST_EVERY = 1.0;
const SEND_EVERY = 0.06;
const SLACK = 25.0;         // so far apart is the same place
const JUMP = 400.0;         // further is not walked but put there
const NEAR_TALK = 1500.0;
const TALK_REACH = 600.0;   // the partner's figure this near ran into them
const TALK_EVERY = 0.7;
const MAKE_RATE = 5.0;
const STEP_RATE = 30.0;     // guest: so many CN a second at most (the host sends 17)
const TALK_LOOK = 0.1;
const TALK_MAX = 30.0;
const FAR_PAUSE = 4.0;      // how long one stands who talks out of our hearing
const DEALT = -77;          // lastRandomBumpLine of one whose next line we have chosen
const MAX_TALKS = 16;
const PIG_REACH = 4096.0;   // the partner's spell flies this far at most

var CoopManager Mgr;
var CoopKeep Kept;
var LevelInfo ForLevel;
var int NumWalkers, NumGens, NextOne;
var string Who[256];
var vector Owed[256];       // guest: how far this one still has to catch up
var byte bStunned[256];     // a pig that was stunned at the last look
var float ListAt, SendAt, TalkAt, LookAt, Makes, MakesAt, Steps, StepsAt;
// who is talking to a player
var name Talk[16];
var float TalkSince[16];
var byte bMate[16];         // ... to the partner
var byte bCaptures[16], bTurns[16]; // what we changed on them meanwhile
var int NumTalks;
var bool bLed;              // the partner was here: lines are dealt

function Init(CoopManager m)
{
    Mgr = m;
    LevelReset();
}

function LevelReset()
{
    ForLevel = None;
    NumWalkers = 0;
    NumGens = 0;
    ListAt = 0;
    SendAt = 0;
    TalkAt = 0;
    LookAt = 0;
    NumTalks = 0;
    bLed = false;
}

static function bool Walks(HChar h)
{
    return !h.bDeleteMe && (h.IsInState('patrol') || h.IsInState('statePatrolPointPause'))
        && int(h.ePatrolType) == 0 && PatrolPoint(h.navP) != None;
}

function List()
{
    local HChar h;
    local CreatureGenerator g;
    local int i, j;

    NumWalkers = 0;
    NumGens = 0;
    foreach Mgr.AllActors(class'CreatureGenerator', g)
    {
        if (g.IsA('CoopCrowdMaker'))
            continue;
        if (NumGens < ArrayCount(Kept.Gens))
        {
            Kept.Gens[NumGens] = g;
            NumGens++;
        }
        for (j = 0; j < 20; j++)
        {
            // (the game never frees the place of one that has gone: it would
            // count it as gone again and again, and run out of places)
            if (g.Creatures[j] != None && g.Creatures[j].bDeleteMe)
                g.Creatures[j] = None;
            if (HChar(g.Creatures[j]) != None && NumWalkers < MAX_WALKERS)
                Add(HChar(g.Creatures[j]), string(g.Name)$":"$j);
        }
        // (nor does it notice one that left at the end of its path: after a
        // while nobody would come any more)
        Count(g);
    }
    i = NumWalkers;
    foreach Mgr.AllActors(class'HChar', h)
    {
        if (NumWalkers >= MAX_WALKERS)
            break;
        if (class'CoopExtFoes'.static.IsFoe(h) || !(h.bUseBumpLine || Walks(h) || h.IsA('DD39Pig')) || Listed(h, i))
            continue;
        Add(h, string(h.Name));
    }
    for (i = 0; i < NumWalkers; i++)
        Deal(Kept.Walkers[i], true);
}

function bool Listed(HChar h, int n)
{
    local int i;

    for (i = 0; i < n; i++)
        if (Kept.Walkers[i] == h)
            return true;
    return false;
}

function Add(HChar h, string id)
{
    if (Kept.Walkers[NumWalkers] != h)
    {
        Owed[NumWalkers] = vect(0,0,0);
        bStunned[NumWalkers] = byte(h.IsInState('stateStun'));
    }
    Kept.Walkers[NumWalkers] = h;
    Who[NumWalkers] = id;
    NumWalkers++;
}

function Tick(float dt)
{
    local float now;

    if (Kept == None || !Mgr.PartnerOnMap())
    {
        if (bLed)
            LetGo();
        ForLevel = None;
        return;
    }
    bLed = true;
    now = Mgr.Level.TimeSeconds;
    if (ForLevel != Mgr.Level || now >= ListAt || ListAt > now + LIST_EVERY)
    {
        ForLevel = Mgr.Level;
        ListAt = now + LIST_EVERY;
        List();
    }
    LeadGens();
    TurnTalkers(dt);
    if (now >= LookAt || LookAt > now + TALK_LOOK)
    {
        LookAt = now + TALK_LOOK;
        LookForTalks();
        LookForPigs();
    }
    if (!Mgr.bIsHost)
        CatchUp(dt);
    else if (now >= SendAt || SendAt > now + SEND_EVERY)
    {
        SendAt = now + SEND_EVERY;
        SendOne();
    }
}

function SendOne()
{
    local int i, j, tries, bits, kind;
    local HChar h;
    local CreatureGenerator g;

    for (tries = 0; tries < NumWalkers + NumGens; tries++)
    {
        NextOne = (NextOne + 1) % (NumWalkers + NumGens);
        i = NextOne;
        if (i >= NumWalkers)
        {
            g = Kept.Gens[i - NumWalkers];
            if (g == None)
                continue;
            for (j = 0; j < 20; j++)
                if (g.Creatures[j] != None)
                    bits = bits | (1 << j);
            Mgr.SendPeer("CG|"$g.Name$"|"$bits);
            return;
        }
        h = Kept.Walkers[i];
        if (h == None || !Walks(h))
            continue;
        kind = -1;
        g = GenOf(Who[i], j);
        if (g != None)
        {
            if (g.Creatures[j] != h)
                continue;
            kind = KindIn(g, h);
        }
        Mgr.SendPeer("CN|"$Who[i]$"|"$kind$"|"$int(h.Location.X)$"|"$int(h.Location.Y)$"|"$int(h.Location.Z)
            $"|"$h.navP.Name$"|"$h.fTimeOnPath);
        return;
    }
}

// The generator and place that id names, or None.
function CreatureGenerator GenOf(string id, out int slot)
{
    local int i;

    i = InStr(id, ":");
    if (i < 0)
        return None;
    slot = int(Mid(id, i + 1));
    if (slot < 0 || slot > 19)
        return None;
    return FindGen(Left(id, i));
}

function CreatureGenerator FindGen(string s)
{
    local int i;

    for (i = 0; i < NumGens; i++)
        if (Kept.Gens[i] != None && string(Kept.Gens[i].Name) == s)
            return Kept.Gens[i];
    return None;
}

function int Find(string id)
{
    local int i;

    for (i = 0; i < NumWalkers; i++)
        if (Who[i] == id && Kept.Walkers[i] != None && !Kept.Walkers[i].bDeleteMe)
            return i;
    return -1;
}

function CatchUp(float dt)
{
    local int i;
    local HChar h;
    local vector V;
    local float d;

    for (i = 0; i < NumWalkers; i++)
    {
        if (Owed[i] == vect(0,0,0))
            continue;
        h = Kept.Walkers[i];
        if (h == None || !Walks(h))
        {
            Owed[i] = vect(0,0,0);
            continue;
        }
        d = VSize(Owed[i]);
        V = Owed[i] / d * FMin(d, FMax(60, d) * dt);
        h.MoveSmooth(V);
        Owed[i] -= V;
        if (d < 2)
            Owed[i] = vect(0,0,0);
    }
}

// Each game's pigs see only their own player: one stunned in one game went on
// squealing at the other player, and woke the sleeper.
function LookForPigs()
{
    local int i;
    local byte b;

    for (i = 0; i < NumWalkers; i++)
    {
        if (Kept.Walkers[i] == None || !Kept.Walkers[i].IsA('DD39Pig'))
            continue;
        b = byte(Kept.Walkers[i].IsInState('stateStun'));
        if (b != 0 && bStunned[i] == 0)
            Mgr.SendPeer("CP|"$Who[i]);
        bStunned[i] = b;
    }
}

function PeerPig(string id)
{
    local int i;
    local HChar h;

    i = Find(id);
    if (i < 0)
        return;
    h = Kept.Walkers[i];
    // (as the game does it when a spell hits: not one that eats or sleeps)
    if (!h.IsA('DD39Pig') || h.eVulnerableToSpell != SPELL_Rictusempra || h.IsInState('stateStun') || h.IsInState('stateEat')
        || VSize(h.Location - Mgr.RLoc) > PIG_REACH)
        return;
    bStunned[i] = 1;
    h.HandleSpellRictusempra();
}

function bool PeerMessage(out string parts[24], int n)
{
    if (parts[2] != "CN" && parts[2] != "CG" && parts[2] != "CB" && parts[2] != "CP")
        return false;
    if (Kept == None || ForLevel != Mgr.Level || !Mgr.PartnerOnMap() || CoopExtMain(Mgr.Ext).Cut.BigScene())
        return true;
    // (while the game stands still nobody comes or goes)
    if (parts[2] != "CB" && Mgr.Level.Pauser != "")
        return true;
    if (parts[2] == "CP" && n >= 4)
        PeerPig(parts[3]);
    else if (parts[2] == "CB" && n >= 5)
        PeerBump(parts[3], int(parts[4]));
    else if (parts[2] == "CN" && n >= 10 && !Mgr.bIsHost)
        PeerWalks(parts);
    else if (parts[2] == "CG" && n >= 5 && !Mgr.bIsHost)
        PeerGen(parts[3], int(parts[4]));
    return true;
}

function PeerGen(string who, int bits)
{
    local CreatureGenerator g;
    local int j;

    g = FindGen(who);
    if (g == None)
        return;
    for (j = 0; j < 20; j++)
        if ((bits & (1 << j)) == 0 && g.Creatures[j] != None)
        {
            Remove(g, j);
            ListAt = 0;
        }
}

function PatrolPoint FindPoint(string s)
{
    local PatrolPoint p;

    foreach Mgr.AllActors(class'PatrolPoint', p)
        if (string(p.Name) == s)
            return p;
    return None;
}

function PeerWalks(out string parts[24])
{
    local int i, slot, kind;
    local CreatureGenerator g;
    local HChar h;
    local vector L, D;
    local PatrolPoint p, ours;
    local float far;

    far = Mgr.Level.TimeSeconds;
    if (StepsAt > far)
        StepsAt = 0;
    Steps = FMin(60, Steps + (far - StepsAt) * STEP_RATE);
    StepsAt = far;
    if (Steps < 1)
        return;
    Steps -= 1;
    L.X = class'CoopManager'.static.PeerFloat(parts[5], 1000000);
    L.Y = class'CoopManager'.static.PeerFloat(parts[6], 1000000);
    L.Z = class'CoopManager'.static.PeerFloat(parts[7], 1000000);
    g = GenOf(parts[3], slot);
    if (g != None)
    {
        kind = int(parts[4]);
        h = HChar(g.Creatures[slot]);
        if (kind < 0 || kind >= g.HowManyBaseCreatures)
            return;
        if (h == None || KindIn(g, h) != kind)
        {
            if (!MayMake())
                return;
            Make(g, slot, kind);
            List();
            h = HChar(g.Creatures[slot]);
            if (h == None)
                h = MakeAt(g, slot, kind, L);
            if (h == None)
                return;
        }
    }
    i = Find(parts[3]);
    if (i < 0)
        return;
    h = Kept.Walkers[i];
    if (!Walks(h))
        return;
    D = L - h.Location;
    D.Z = 0;
    far = VSize(D);
    ours = PatrolPoint(h.navP);
    // (a point that sets something off is reached on foot)
    if (string(ours.Name) != parts[8] && far > 2 * SLACK && ours.EventToSend == '' && ours.ActionKeyword == '' && !ours.bDestroyPawn)
    {
        p = FindPoint(parts[8]);
        if (p == None || p.EventToSend != '' || p.ActionKeyword != '' || p.bDestroyPawn)
            return;
        h.navP = p;
        h.LastNavP = p.PrevPatrolPoint;
        if (h.LastNavP == None)
            h.LastNavP = ours;
        h.LastLevelTime = 0;
        h.fTimeOnPath = FClamp(class'CoopManager'.static.PeerFloat(parts[9], 1), 0, 1);
        h.GotoState('patrol');
    }
    else if (far > 2 * SLACK && string(ours.Name) == parts[8])
        h.fTimeOnPath = FClamp(class'CoopManager'.static.PeerFloat(parts[9], 1), 0, 1);
    if (far < SLACK)
        D = vect(0,0,0);
    else if (far > JUMP || !Mgr.Player.Cam.CameraCanSeeYou(h.Location))
    {
        if (h.SetLocation(L))
            h.vLastLocation = L;
        D = vect(0,0,0);
    }
    Owed[i] = D;
}

// Somebody stands where they come from: this one comes where the host's is by
// now, or not yet.
function HChar MakeAt(CreatureGenerator g, int slot, int kind, vector L)
{
    local HChar h, InWay[8];
    local int i, n;

    if (g.FirstPP == None || VSize(L - g.FirstPP.Location) < 150)
        return None;
    foreach Mgr.RadiusActors(class'HChar', h, 150, g.FirstPP.Location)
        if (h != Mgr.Puppet && h.bBlockActors && n < ArrayCount(InWay))
        {
            InWay[n] = h;
            n++;
            h.SetCollision(h.bCollideActors, false, h.bBlockPlayers);
        }
    Make(g, slot, kind);
    for (i = 0; i < n; i++)
        InWay[i].SetCollision(InWay[i].bCollideActors, true, InWay[i].bBlockPlayers);
    h = HChar(g.Creatures[slot]);
    if (h != None && !h.SetLocation(L))
    {
        Remove(g, slot);
        h = None;
    }
    if (h != None)
        h.vLastLocation = L;
    List();
    return h;
}

function bool MayMake()
{
    local float now;

    now = Mgr.Level.TimeSeconds;
    if (MakesAt > now)
        MakesAt = 0;
    Makes = FMin(40, Makes + (now - MakesAt) * MAKE_RATE);
    MakesAt = now;
    if (Makes < 1)
        return false;
    Makes -= 1;
    return true;
}

// ---------------------------------------------------------------- generators

// Which of g's creatures p is.
function int KindIn(CreatureGenerator g, HPawn p)
{
    local int i;

    for (i = 0; i < g.HowManyBaseCreatures; i++)
        if (g.BaseCreatureToSpawn[i] == p.Class && (HChar(p) == None || HChar(p).BumpLineSet == g.BaseBumpLineSet[i]))
            return i;
    return -1;
}

function Make(CreatureGenerator g, int slot, int k)
{
    local CoopCrowdMaker m;

    if (Kept.Maker == None)
    {
        foreach Mgr.AllActors(class'CoopCrowdMaker', m)
            break;      // (from a save)
        if (m == None)
            m = Mgr.Spawn(class'CoopCrowdMaker', , , , , true);
        if (m == None)
            return;
        Kept.Maker = m;
    }
    Remove(g, slot);
    Kept.Maker.Make(g, slot, k);
    Count(g);
}

function Remove(CreatureGenerator g, int slot)
{
    if (g.Creatures[slot] == None)
        return;
    g.Creatures[slot].Destroy();
    g.Creatures[slot] = None;
    Count(g);
}

function Count(CreatureGenerator g)
{
    local int i;

    g.NumCreatures = 0;
    for (i = 0; i < 20; i++)
        if (g.Creatures[i] != None)
            g.NumCreatures++;
}

// The guest's generators never come to their turn. The host's let nobody
// appear or go before the partner's eyes either.
function LeadGens()
{
    local CreatureGenerator g;
    local int i, j;

    for (i = 0; i < NumGens; i++)
    {
        g = Kept.Gens[i];
        if (g == None)
            continue;
        if (!Mgr.bIsHost)
        {
            g.fCurrTime = -1;
            continue;
        }
        if (g.fCurrTime < g.fWaitTime - 0.3)
            continue;
        if (g.FirstPP != None && g.NumCreatures < g.MaxCreatures && PartnerSees(g, g.FirstPP.Location))
        {
            g.fCurrTime = g.fWaitTime - 0.3;
            continue;
        }
        for (j = 0; j < 20; j++)
            if (g.Creatures[j] != None && g.Lifes[j] + g.fWaitTime >= g.TotalLifes[j] && PartnerSees(g, g.Creatures[j].Location))
                g.Lifes[j] = g.TotalLifes[j] - g.fWaitTime - 1;
    }
}

function bool PartnerSees(CreatureGenerator g, vector L)
{
    return Mgr.Puppet != None && VSize(L - Mgr.Puppet.Location) <= g.TooFar
        && Mgr.Puppet.FastTrace(L + vect(0,0,40), Mgr.Puppet.Location + vect(0,0,40));
}

// ---------------------------------------------------------------- talking

// Someone who says a line by chance: we choose it beforehand, so that we know
// which it was. bOn false: by chance again.
function Deal(HChar h, bool bOn)
{
    local string set;
    local int n, last;

    if (h == None || h.bDeleteMe)
        return;
    if (!bOn)
    {
        if (h.lastRandomBumpLine == DEALT)
        {
            h.bDoRandomBumpLine = true;
            h.lastRandomBumpLine = h.default.lastRandomBumpLine;
            h.curBumpLine = 0;
        }
        return;
    }
    if (!h.bDoRandomBumpLine || !h.bUseBumpLine || h.IsInState('DoingBumpLine'))
        return;
    set = h.BumpLineSet;
    if (h.BumpLineSetPrefix != "")
        set = h.BumpLineSetPrefix$"_"$set;
    n = int(Localize(set, "Count", h.BumpSetFile));
    if (n < 1)
        return;
    last = -1;
    if (h.curBumpLine > 0)
        last = h.curBumpLine - 1;
    h.curBumpLine = Rand(n);
    if (h.curBumpLine == last)
        h.curBumpLine = (last + 1) % n;
    h.bDoRandomBumpLine = false;
    h.lastRandomBumpLine = DEALT;
}

// The partner has left: everybody as the game has them.
function LetGo()
{
    local HChar h;

    bLed = false;
    foreach Mgr.AllActors(class'HChar', h)
    {
        EndTalk(h, FindTalk(h.Name));
        Deal(h, false);
    }
    NumTalks = 0;
}

function int FindTalk(name who)
{
    local int i;

    for (i = 0; i < NumTalks; i++)
        if (Talk[i] == who)
            return i;
    return -1;
}

function AddTalk(HChar h, bool bToMate, bool bCapture)
{
    if (NumTalks >= MAX_TALKS)
        return;
    Talk[NumTalks] = h.Name;
    TalkSince[NumTalks] = Mgr.Level.TimeSeconds;
    bMate[NumTalks] = byte(bToMate);
    bCaptures[NumTalks] = byte(bCapture);
    bTurns[NumTalks] = byte(h.bRotateToDesired);
    NumTalks++;
}

function EndTalk(HChar h, int k)
{
    if (k < 0)
        return;
    if (h != None && bMate[k] != 0)
    {
        h.bBumpCaptureHarry = bCaptures[k] != 0;
        h.bRotateToDesired = bTurns[k] != 0;
    }
    NumTalks--;
    Talk[k] = Talk[NumTalks];
    TalkSince[k] = TalkSince[NumTalks];
    bMate[k] = bMate[NumTalks];
    bCaptures[k] = bCaptures[NumTalks];
    bTurns[k] = bTurns[NumTalks];
}

// Who has begun to talk, and who is done.
function LookForTalks()
{
    local HChar h;
    local int i, k;

    for (i = 0; i < NumWalkers; i++)
    {
        h = Kept.Walkers[i];
        if (h == None || h.bDeleteMe)
            continue;
        if (h.IsInState('DoingBumpLine'))
        {
            if (FindTalk(h.Name) >= 0)
                continue;
            // our player ran into them: the line is the one before the next
            AddTalk(h, false, false);
            Mgr.SendPeer("CB|"$Who[i]$"|"$Max(0, h.curBumpLine - 1));
        }
        else if (NumTalks > 0)
        {
            k = FindTalk(h.Name);
            if (k < 0)
                continue;
            EndTalk(h, k);
            if (h.lastRandomBumpLine == DEALT)
            {
                h.bDoRandomBumpLine = true;     // the next one
                Deal(h, true);
            }
        }
    }
    for (k = NumTalks - 1; k >= 0; k--)
    {
        if (Mgr.Level.TimeSeconds - TalkSince[k] <= TALK_MAX)
            continue;
        // (still at it: the time went on while the game was paused)
        h = None;
        for (i = 0; i < NumWalkers; i++)
            if (Kept.Walkers[i] != None && !Kept.Walkers[i].bDeleteMe && Kept.Walkers[i].Name == Talk[k])
                h = Kept.Walkers[i];
        if (h == None || !h.IsInState('DoingBumpLine'))
            EndTalk(h, k);
    }
}

// Who talks to the partner looks at the partner's figure.
function TurnTalkers(float dt)
{
    local int i, k, turn;
    local rotator R;
    local HChar h;

    if (NumTalks == 0 || Mgr.Puppet == None)
        return;
    for (i = 0; i < NumWalkers; i++)
    {
        h = Kept.Walkers[i];
        if (h == None || !h.IsInState('DoingBumpLine'))
            continue;
        k = FindTalk(h.Name);
        if (k < 0 || bMate[k] == 0)
            continue;
        R = h.Rotation;
        turn = (rotator(Mgr.Puppet.Location - h.Location).Yaw - R.Yaw) & 65535;
        if (turn > 32767)
            turn -= 65536;
        R.Yaw += Clamp(turn, -50000 * dt, 50000 * dt);
        h.SetRotation(R);
    }
}

// The partner ran into h. bNear: we are close enough to hear it, too.
function Say(HChar h, int line, bool bNear)
{
    local TimedCue t;
    local bool bRandom, bCapture;
    local int cur;

    if (!h.bUseBumpLine || h.CutNotifyActor != None || h.IsInState('DoingBumpLine') || NumTalks >= MAX_TALKS)
        return;
    // (it must not let go of our player, whom it does not hold)
    bCapture = h.bBumpCaptureHarry;
    h.bBumpCaptureHarry = false;
    if (bNear)
    {
        bRandom = h.bDoRandomBumpLine || h.lastRandomBumpLine == DEALT;
        cur = h.curBumpLine;
        h.bDoRandomBumpLine = false;
        h.curBumpLine = line;
        h.DoBumpLine();
        if (bRandom)
        {
            h.curBumpLine = cur;
            h.bDoRandomBumpLine = h.lastRandomBumpLine != DEALT;
        }
        if (!h.IsInState('DoingBumpLine'))
        {
            h.bBumpCaptureHarry = bCapture;
            return;
        }
    }
    else
    {
        h.SavedPreBumpState = h.GetStateName();
        h.SavedPreBumpRot = h.Rotation;
        h.CutNotifyActor = h;
        t = h.Spawn(class'TimedCue');
        t.CutNotifyActor = h;
        t.SetupTimer(FAR_PAUSE, "_BumpLineCue");
        h.GotoState('DoingBumpLine');
    }
    AddTalk(h, true, bCapture);
    h.bRotateToDesired = false;
}

function PeerBump(string id, int line)
{
    local int i;
    local HChar h;
    local bool bNear;

    i = Find(id);
    if (i < 0 || line < 0 || line > 99 || Mgr.Puppet == None || Mgr.Level.TimeSeconds < TalkAt)
        return;
    h = Kept.Walkers[i];
    if (VSize(h.Location - Mgr.Puppet.Location) > TALK_REACH || !(Walks(h) || h.IsInState('stateIdle')))
        return;
    TalkAt = Mgr.Level.TimeSeconds + TALK_EVERY;
    Owed[i] = vect(0,0,0);
    bNear = VSize(h.Location - Mgr.Player.Location) < NEAR_TALK;
    for (i = 0; i < NumWalkers; i++)
        if (Kept.Walkers[i] != None && Kept.Walkers[i].IsInState('DoingBumpLine'))
            bNear = false;      // someone talks here already
    Say(h, line, bNear);
}

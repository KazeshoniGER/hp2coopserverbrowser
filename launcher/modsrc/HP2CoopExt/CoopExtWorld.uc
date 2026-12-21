//================================================================================
// CoopExtWorld - one world for both players: the map's moving parts (doors,
// lifts, the moving staircases, platforms, crates) and its triggers.
//
// Moving parts: each game watches its movers. A change of ours (starts
// moving, stops, goes to another keyframe, a crate pushed somewhere) gets
// a number one higher than the last change of that mover and goes to the
// partner (MV). The higher number wins; at the same number the host's. A
// change from the partner is taken over the way the game moves movers, so
// whoever stands on it moves with it. A partner who comes onto our map gets
// every mover that has changed.
//
// Triggers: the partner's figure walks through our triggers too. One it
// enters fires here as if we had entered it (pressure plates, lift calls,
// doors), and leaving it is passed on as well. Left out are triggers that
// would start a cutscene (those have their own sync), change the level, or
// do something only for the one standing there (music, hints, saves,
// views, the map parts hidden around a player).
//
// From the partner only: names of movers of this map, keyframe numbers in
// range, places on the mover's own path. Nothing is spawned.
//================================================================================

class CoopExtWorld extends Object;

const MAX_MOVERS = 512;
const MAX_TRIGS = 256;
const SCAN_EVERY = 0.1;
const RESEND_EVERY = 2.0;     // a recent change of ours goes again (lost packets)
const RECENT = 10.0;          // ... for this long after it happened
const SEND_BATCH = 24;        // movers one scan sends at most
const SETTLE_TIME = 0.25;     // a mover at rest glides this long to the partner's place
const PATH_MARGIN = 96.0;     // a mover's place from the partner: this near its own path
const CRATE_REACH = 4096.0;   // ... a crate: this near where it started
const MV_RATE = 120.0;        // movers a second we take from the partner
const MV_BURST = 240.0;

var CoopManager Mgr;
var CoopExtMatch Match;
var LevelInfo ForLevel;

var Mover Movers[512];
var string MName[512];
var int Gen[512];             // number of the newest change we know of
var string Sig[512];          // its state at our last look (see SigOf)
var float ChangedAt[512], SentAt[512];
var byte bSettle[512];        // gliding to the partner's place at rest
var byte SettleKey[512], SettlePrev[512];
var int NumMovers;
var float ScanAt;
var bool bPartnerHere;
var int SyncNext;             // sending every changed mover: the next one, -1 none
var float Tokens, TokensAt;
var bool bBadLogged;

var Triggers Trigs[256];
var byte bTrigIn[256];        // the partner's figure is in it
var int NumTrigs;

function Init(CoopManager m, CoopExtMatch ma)
{
    Mgr = m;
    Match = ma;
    LevelReset();
}

function LevelReset()
{
    ForLevel = None;
    NumMovers = 0;
    NumTrigs = 0;
    bPartnerHere = false;
    SyncNext = -1;
    ScanAt = 0;
}

// The movers and triggers of this level, once (both games load the same
// map, so the names are the same in both).
function Build()
{
    local Mover m;
    local Triggers t;

    if (ForLevel == Mgr.Level)
        return;
    LevelReset();
    ForLevel = Mgr.Level;
    foreach Mgr.AllActors(class'Mover', m)
    {
        if (NumMovers >= MAX_MOVERS)
            break;
        // turn on their own, the same in both games
        if (m.IsA('RotatingMover'))
            continue;
        Movers[NumMovers] = m;
        MName[NumMovers] = string(m.Name);
        Gen[NumMovers] = 0;
        Sig[NumMovers] = SigOf(m);
        ChangedAt[NumMovers] = -100;
        SentAt[NumMovers] = -100;
        bSettle[NumMovers] = 0;
        NumMovers++;
    }
    foreach Mgr.AllActors(class'Triggers', t)
    {
        if (NumTrigs >= MAX_TRIGS)
            break;
        if (!ProxyClass(t) || !SafeEvent(t.Event, 0))
            continue;
        Trigs[NumTrigs] = t;
        bTrigIn[NumTrigs] = 0;
        NumTrigs++;
    }
    Mgr.LogMsg("world sync: "$NumMovers$" movers, "$NumTrigs$" triggers the partner can use");
}

function bool PartnerHere()
{
    return Mgr.bConnected && Mgr.RemoteMap == Mgr.MapName()
        && Mgr.Level.TimeSeconds - Mgr.LastRecvTime < 2.0
        && !Match.Playing() && !Match.Watching();
}

function Tick(float dt)
{
    local bool here;

    if (Mgr.Player == None)
        return;
    Build();
    if (Mgr.Level.TimeSeconds < ScanAt)
        return;
    ScanAt = Mgr.Level.TimeSeconds + SCAN_EVERY;
    here = PartnerHere();
    if (here && !bPartnerHere)
        SyncNext = 0;
    bPartnerHere = here;
    ScanMovers(here);
    if (here)
        TriggerTick();
}

// ---------------------------------------------------------------------------
// Movers
// ---------------------------------------------------------------------------

// What a change is: another keyframe, moving or not, and at rest the place
// (a crate stops anywhere).
function string SigOf(Mover m)
{
    local string s;

    s = m.KeyNum$"/"$m.PrevKeyNum;
    if (m.bInterpolating)
        return s$"/m";
    return s$"/"$int(m.Location.X)$","$int(m.Location.Y)$","$int(m.Location.Z)
        $"/"$(m.Rotation.Pitch & 65535)$","$(m.Rotation.Yaw & 65535)$","$(m.Rotation.Roll & 65535);
}

function ScanMovers(bool here)
{
    local int i, sent;
    local Mover m;
    local string s;
    local float now;

    now = Mgr.Level.TimeSeconds;
    for (i = 0; i < NumMovers; i++)
    {
        m = Movers[i];
        if (m == None || m.bDeleteMe)
            continue;
        if (bSettle[i] != 0)
        {
            // our glide to the partner's place: not a change of ours
            if (m.bInterpolating)
                continue;
            bSettle[i] = 0;
            m.KeyNum = SettleKey[i];
            m.PrevKeyNum = SettlePrev[i];
            Sig[i] = SigOf(m);
            continue;
        }
        s = SigOf(m);
        if (s != Sig[i])
        {
            Sig[i] = s;
            Gen[i]++;
            ChangedAt[i] = now;
            if (here && sent < SEND_BATCH)
            {
                SendMover(i);
                sent++;
            }
        }
        else if (here && sent < SEND_BATCH && Gen[i] > 0
            && now - ChangedAt[i] < RECENT && now - SentAt[i] >= RESEND_EVERY)
        {
            SendMover(i);
            sent++;
        }
    }
    // the partner came onto our map: every mover that has changed
    while (here && SyncNext >= 0 && SyncNext < NumMovers && sent < SEND_BATCH)
    {
        if (Gen[SyncNext] > 0 && Movers[SyncNext] != None && !Movers[SyncNext].bDeleteMe)
        {
            SendMover(SyncNext);
            sent++;
        }
        SyncNext++;
    }
    if (SyncNext >= NumMovers)
        SyncNext = -1;
}

function SendMover(int i)
{
    local Mover m;
    local string moving;

    m = Movers[i];
    SentAt[i] = Mgr.Level.TimeSeconds;
    moving = "0";
    if (m.bInterpolating)
        moving = "1";
    Mgr.SendPeer("MV|"$MName[i]$"|"$Gen[i]$"|"$m.KeyNum$"|"$m.PrevKeyNum$"|"$moving
        $"|"$int(m.PhysAlpha * 1000)$"|"$int(m.PhysRate * 1000)
        $"|"$VecText(m.OldPos)$"|"$RotText(m.OldRot)
        $"|"$VecText(m.Location)$"|"$RotText(m.Rotation)
        $"|"$VecText(m.BasePos + m.KeyPos[m.KeyNum]));
}

static function string VecText(vector v)
{
    return int(v.X)$","$int(v.Y)$","$int(v.Z);
}

static function string RotText(rotator r)
{
    return r.Pitch$","$r.Yaw$","$r.Roll;
}

static function bool ParseVec(string s, out vector v)
{
    local string p[24];

    if (Len(s) > 40 || class'CoopManager'.static.StrSplit(s, ",", p) != 3)
        return false;
    v.X = class'CoopManager'.static.PeerFloat(p[0], 1000000);
    v.Y = class'CoopManager'.static.PeerFloat(p[1], 1000000);
    v.Z = class'CoopManager'.static.PeerFloat(p[2], 1000000);
    return true;
}

static function bool ParseRot(string s, out rotator r)
{
    local string p[24];

    if (Len(s) > 40 || class'CoopManager'.static.StrSplit(s, ",", p) != 3)
        return false;
    r.Pitch = Clamp(int(p[0]), -262144, 262144);
    r.Yaw = Clamp(int(p[1]), -262144, 262144);
    r.Roll = Clamp(int(p[2]), -262144, 262144);
    return true;
}

function int FindMover(string s)
{
    local int i;

    for (i = 0; i < NumMovers; i++)
        if (MName[i] == s)
            return i;
    return -1;
}

function int LastKey(Mover m)
{
    return Clamp(int(m.NumKeys) - 1, 0, 7);
}

// A place the partner names for a mover must lie on that mover's own path
// (the box around its keyframes); a crate anywhere near where it started.
function bool OnPath(Mover m, vector v)
{
    local vector lo, hi, p;
    local int k;
    local float margin;

    if (m.IsA('GridMover'))
        return VSize(v - m.BasePos) <= CRATE_REACH;
    lo = m.BasePos + m.KeyPos[0];
    hi = lo;
    for (k = 1; k <= LastKey(m); k++)
    {
        p = m.BasePos + m.KeyPos[k];
        lo.X = FMin(lo.X, p.X);
        lo.Y = FMin(lo.Y, p.Y);
        lo.Z = FMin(lo.Z, p.Z);
        hi.X = FMax(hi.X, p.X);
        hi.Y = FMax(hi.Y, p.Y);
        hi.Z = FMax(hi.Z, p.Z);
    }
    margin = PATH_MARGIN;
    return v.X >= lo.X - margin && v.X <= hi.X + margin
        && v.Y >= lo.Y - margin && v.Y <= hi.Y + margin
        && v.Z >= lo.Z - margin && v.Z <= hi.Z + margin;
}

static function bool SameRot(rotator a, rotator b)
{
    return (a.Pitch & 65535) == (b.Pitch & 65535) && (a.Yaw & 65535) == (b.Yaw & 65535)
        && (a.Roll & 65535) == (b.Roll & 65535);
}

// MV from the partner. True if it was one of ours.
function bool PeerMessage(out string parts[24], int n)
{
    local int i, g, key, prev;
    local Mover m;
    local float alpha, rate;
    local vector op, loc, tgt;
    local rotator orot, lrot;

    if (parts[2] != "MV")
        return false;
    if (n < 15 || Mgr.Player == None)
        return true;
    Build();
    if (!PartnerHere())
        return true;
    Tokens = FMin(MV_BURST, Tokens + (Mgr.Level.TimeSeconds - TokensAt) * MV_RATE);
    TokensAt = Mgr.Level.TimeSeconds;
    if (Tokens < 1)
        return true;
    Tokens -= 1;
    i = FindMover(parts[3]);
    if (i < 0)
        return true;
    m = Movers[i];
    if (m == None || m.bDeleteMe)
        return true;
    g = int(parts[4]);
    if (g <= 0 || g > Gen[i] + 100000 || g < Gen[i] || (g == Gen[i] && Mgr.bIsHost))
        return true;
    key = Clamp(int(parts[5]), 0, LastKey(m));
    prev = Clamp(int(parts[6]), 0, LastKey(m));
    alpha = FClamp(float(parts[8]) / 1000.0, 0.0, 1.0);
    rate = FClamp(float(parts[9]) / 1000.0, 0.005, 200.0);
    if (!ParseVec(parts[10], op) || !ParseRot(parts[11], orot) || !ParseVec(parts[12], loc)
        || !ParseRot(parts[13], lrot) || !ParseVec(parts[14], tgt))
        return true;
    if (!OnPath(m, op) || !OnPath(m, loc) || !OnPath(m, tgt))
    {
        if (!bBadLogged)
        {
            bBadLogged = true;
            Mgr.LogMsg("world sync: ignored a mover place off its path ("$MName[i]$")");
        }
        return true;
    }
    Gen[i] = g;
    ChangedAt[i] = Mgr.Level.TimeSeconds;
    Adopt(i, m, key, prev, parts[7] == "1", alpha, rate, op, orot, loc, lrot, tgt);
    Sig[i] = SigOf(m);
    return true;
}

// Takes over the partner's mover state. Moving: the same movement from the
// same start, a bit further on (the way over the network). At rest: glides
// there in SETTLE_TIME.
function Adopt(int i, Mover m, int key, int prev, bool bMoving, float alpha, float rate,
    vector op, rotator orot, vector loc, rotator lrot, vector tgt)
{
    // a crate's target is where the push sends it, not a fixed keyframe
    if (m.IsA('GridMover'))
        m.KeyPos[key] = tgt - m.BasePos;
    bSettle[i] = 0;
    if (bMoving)
    {
        m.OldPos = op;
        m.OldRot = orot;
        m.KeyNum = key;
        m.PrevKeyNum = prev;
        m.PhysRate = rate;
        m.PhysAlpha = FMin(alpha + rate * FClamp(Mgr.EstPingMs / 2000.0, 0.0, 0.5), 0.999);
        m.SetPhysics(PHYS_MovingBrush);
        m.bInterpolating = true;
        return;
    }
    if (!m.bInterpolating && VSize(loc - m.Location) < 2.0 && SameRot(lrot, m.Rotation))
    {
        m.KeyNum = key;
        m.PrevKeyNum = prev;
        return;
    }
    if (m.IsA('GridMover') || VSize(m.BasePos + m.KeyPos[key] - loc) < 4.0)
    {
        m.OldPos = m.Location;
        m.OldRot = m.Rotation;
        m.KeyNum = key;
        m.PrevKeyNum = key;   // no chaining on to the next keyframe
        m.PhysAlpha = 0;
        m.PhysRate = 1.0 / SETTLE_TIME;
        m.SetPhysics(PHYS_MovingBrush);
        m.bInterpolating = true;
        bSettle[i] = 1;
        SettleKey[i] = key;
        SettlePrev[i] = prev;
        return;
    }
    // stopped between keyframes
    m.SetLocation(loc);
    m.SetRotation(lrot);
    m.KeyNum = key;
    m.PrevKeyNum = prev;
}

// ---------------------------------------------------------------------------
// Triggers the partner's figure walks through
// ---------------------------------------------------------------------------

// Triggers that act on the world. Others are the player's own: level
// changes, saves, music, hints, views, lessons and duels, map parts hidden
// around a player, items given.
static function bool ProxyClass(Actor t)
{
    local name c;

    c = t.Class.Name;
    return c == 'Trigger' || c == 'ElevatorTrigger' || c == 'PuzzleTrigger' || c == 'DestroyTrigger'
        || c == 'M212DestroyTrigger' || c == 'DisableTrigger' || c == 'ParticleTrigger';
}

// What only the one who fires it should get.
static function bool LocalOnly(Actor a)
{
    return a.IsA('CutScene') || a.IsA('TriggerChangeLevel') || a.IsA('M212ChangeLevel') || a.IsA('SavePoint')
        || a.IsA('PopupTrigger') || a.IsA('MessageTrigger') || a.IsA('TitleTextTrigger')
        || a.IsA('MusicTrigger') || a.IsA('NewMusicTrigger') || a.IsA('MusicEvent')
        || a.IsA('FadeViewTrigger') || a.IsA('TriggerShakeCamera') || a.IsA('TriggeredViewFlash') || a.IsA('CameraTrigger')
        || a.IsA('SpellLessonTrigger') || a.IsA('DuelTrigger') || a.IsA('BossEncounterTrigger') || a.IsA('SpellChallengeTrigger')
        || a.IsA('hideTrigger') || a.IsA('M212HideTrigger') || a.IsA('TriggerEndDemo') || a.IsA('HarryToGoyleTrigger')
        || a.IsA('giveTrigger') || a.IsA('SpecialEvent') || a.IsA('TriggerTurnOnAllSpells') || a.IsA('CardLockTrigger')
        || a.IsA('StarsTrigger') || a.IsA('GiveHousePoints') || a.IsA('PlayerPawn');
}

// Everything the event reaches (through dispatchers, counters and what the
// targets fire in turn, a few steps deep) acts on the world.
function bool SafeEvent(name ev, int depth)
{
    local Actor a;
    local int k;

    if (ev == '')
        return depth > 0;
    if (depth > 4)
        return true;
    foreach Mgr.AllActors(class'Actor', a, ev)
    {
        if (LocalOnly(a))
            return false;
        if (Dispatcher(a) != None)
        {
            for (k = 0; k < 8; k++)
                if (Dispatcher(a).OutEvents[k] != '' && !SafeEvent(Dispatcher(a).OutEvents[k], depth + 1))
                    return false;
        }
        else if (RoundRobin(a) != None)
        {
            for (k = 0; k < 16; k++)
                if (RoundRobin(a).OutEvents[k] != '' && !SafeEvent(RoundRobin(a).OutEvents[k], depth + 1))
                    return false;
        }
        if (a.Event != '' && a.Event != ev && !SafeEvent(a.Event, depth + 1))
            return false;
    }
    return true;
}

static function bool Inside(Actor t, vector L, float r, float h)
{
    local float dx, dy;

    if (Abs(L.Z - t.Location.Z) > t.CollisionHeight + h)
        return false;
    dx = L.X - t.Location.X;
    dy = L.Y - t.Location.Y;
    return dx * dx + dy * dy <= Square(t.CollisionRadius + r);
}

// The partner's figure entered or left one of our triggers: as if our own
// figure had (unless we stand in it ourselves).
function TriggerTick()
{
    local int i;
    local Triggers t;
    local bool bIn;
    local float r, h;

    r = Mgr.Player.CollisionRadius;
    h = Mgr.Player.CollisionHeight;
    for (i = 0; i < NumTrigs; i++)
    {
        t = Trigs[i];
        if (t == None || t.bDeleteMe)
            continue;
        bIn = Inside(t, Mgr.RLoc, r, h);
        if (bIn == (bTrigIn[i] != 0))
            continue;
        bTrigIn[i] = byte(bIn);
        // spent (once only) or switched off; in a cutscene of ours
        if (!t.bCollideActors || Mgr.InCutscene() || Mgr.CutsceneHeld())
            continue;
        if (Inside(t, Mgr.Player.Location, r, h))
            continue;
        if (bIn)
        {
            Mgr.DebugLog("world sync: "$Mgr.RemoteName$" entered "$t.Name);
            t.Touch(Mgr.Player);
        }
        else
            t.UnTouch(Mgr.Player);
    }
}

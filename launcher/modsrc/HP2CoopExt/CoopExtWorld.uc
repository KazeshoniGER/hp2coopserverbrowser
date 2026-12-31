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

const TWICE = 2.5;            // the same event in both games comes this far apart at most
const TWICE_ONCE = 12.0;      // ... and this far where only one thing on the map sends it, once
const ARRIVE_TIME = 2.5;      // host: so long after a mover's arrival what waits for it has moved, too
const SCALE_TIME = 0.25;
const FAR_BURST = 40.0;       // host: so many movers the guest may move from afar without a reason we see ...
const FAR_RATE = 0.2;         // ... and so many more a second
const SET_OFF_REACH = 4096.0; // the guest sets off only what is this near to them
const MAX_MOVERS = 512;
const MAX_TRIGS = 256;
const SCAN_EVERY = 0.1;
const SEND_BATCH = 10;        // movers one scan sends at most (below MV_RATE)
const SETTLE_TIME = 0.25;     // a mover at rest glides this long to the partner's place
const STEP_ASIDE = 32.0;     // a lift held up by our player tries again once they have moved this far
const PATH_MARGIN = 96.0;     // a mover's place from the partner: this near its own path
const CRATE_REACH = 4096.0;   // ... a crate: this near where it started
const CRATE_GLIDE = 24.0;     // a crate further off (or 8 higher or lower) is put there: what lies between would stop it
const BESIDE = 24.0;          // the engine leaves a crate no room this near to a player
const CRATE_STEPS = 6;        // host: so often a second the guest's word moves one crate
const HELD_FOR = 1.0;         // no word where the partner's push ended: our player may push it again after this
const RETRY_EVERY = 0.5;      // a place somebody stands in is tried again this often
const MV_RATE = 120.0;        // movers a second we take from the partner
const MV_BURST = 240.0;

var CoopManager Mgr;
var CoopKeep Kept;
var CoopExtMatch Match;
var LevelInfo ForLevel;
var LevelInfo SafeLevel;
var name SafeName[256];       // events already followed (SafeEvent)
var byte bSafe[256];
var int NumSafe;

var string MName[512];
var int Gen[512];             // number of the newest change we know of
var bool bMet;                // the partner was here on this level already
var int SentGen[512];         // ... and that the partner has or was sent
var int SigKey[512];          // its state at our last look (see Changed)
var vector SigLoc[512];
var rotator SigRot[512];
var byte bSettle[512];        // gliding to the partner's place at rest
var vector RestAt[512];       // a crate: where it stands in the partner's game
var byte bRestDue[512];       // ... and must still get here
var byte bOurPush[512];       // a crate: our own push is under way ...
var vector PushFrom[512];     // ... from here
var vector PushTo[512];       // ... to here
var byte bMeasured[512];      // its real shape is known ...
var vector BoxLo[512];        // ... from here ...
var vector BoxHi[512];        // ... to here, seen from its location
var byte bGoesBack[512];      // ... and it goes back: the partner must hear of it
var byte bHeld[512];          // a crate: a push does nothing to it now ...
var byte bStopped[512];       // ... the partner has said where it stopped
var float HeldAt[512];
var float RetryAt[512];
var vector HeldUpAt[512];     // where our player was as it last set off to its place at rest
var float StepAt[512];        // host: the second in which the guest moved it ...
var byte Steps[512];          // ... and how often
var byte SettleKey[512], SettlePrev[512];
var byte Last[512];           // see LastKey
var byte bFollows[512];       // makes a movement the partner's game runs
var byte FollowKey[512], FollowPrev[512];
var float AdoptAt[512];       // when we took over the partner's state
var byte bOnce[512];          // one thing alone moves it, and that once: 1 yes, 2 no, 0 not looked at
var byte bMovedYet[512];      // has left its first place on this map
var byte bTaken[512];         // has followed the partner's game
var byte bAtEnd[512];         // stands at its last place ...
var float ArriveAt[512];      // ... host: when to look whether what waited for that has moved
var name ScaleTag[4];         // a pair of scales: its movers,
var int ScaleA[4], ScaleB[4]; // ... the two platforms,
var byte ScaleDown[4];        // ... and the place at which A is down (B: at the other end)
var int NumScales;
var int NumMovers;
var float ScanAt;
var bool bPartnerHere;
var float Tokens, TokensAt;
var float FarTokens, FarAt;
var name NearTag[16];         // PeerCanSetOff: what we found a moment ago
var float NearAt[16];
var byte NearIs[16];          // bits: 1 the guest is near, 2 the map has something at all
var byte NearDoubt[16];        // ... and whether only its jumping about spoke against it
var int NearNo;
var bool bBadLogged;
var bool bDoubted;            // it was near, but its place does not count now
var bool bPlaceSure;          // we look at a word we have waited for
var string LateWord[16];      // the guest's words that wait for that
var int LateJumps[16];

var byte bTrigIn[256];        // the partner's figure is in it
var byte bVisit[256];         // ... or was, while our cutscene ran
var byte bDoorTrig[256];      // it moves a door
var byte bTrigOn[256];        // it worked when we last looked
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
    NumScales = 0;
    for (NearNo = 0; NearNo < ArrayCount(NearTag); NearNo++)
        NearTag[NearNo] = '';
    for (NearNo = 0; NearNo < ArrayCount(LateWord); NearNo++)
        LateWord[NearNo] = "";
    NearNo = 0;
    bPartnerHere = false;
    bMet = false;
    ScanAt = 0;
    FarTokens = FAR_BURST;
    FarAt = 0;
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
        Kept.SetMover(NumMovers, m);
        MName[NumMovers] = string(m.Name);
        Gen[NumMovers] = 0;
        Last[NumMovers] = LastKey(m);
        Changed(NumMovers, m);
        SentGen[NumMovers] = 0;
        bSettle[NumMovers] = 0;
        bRestDue[NumMovers] = 0;
        bOurPush[NumMovers] = 0;
        bGoesBack[NumMovers] = 0;
        bMeasured[NumMovers] = 0;
        RetryAt[NumMovers] = 0;
        bHeld[NumMovers] = 0;
        StepAt[NumMovers] = 0;
        Steps[NumMovers] = 0;
        bFollows[NumMovers] = 0;
        AdoptAt[NumMovers] = -100;
        FollowKey[NumMovers] = 0;
        bOnce[NumMovers] = 0;
        bTaken[NumMovers] = 0;
        bMovedYet[NumMovers] = byte(m.KeyNum != 0);
        bAtEnd[NumMovers] = byte(AtEnd(NumMovers, m));
        ArriveAt[NumMovers] = 0;
        // (a save made while HoldPush held it)
        if (m.IsA('GridMover') && !m.bInterpolating && !m.bTriggerOnceOnly)
            m.Enable('Bump');
        if (OpensForGood(m))
            m.MoverEncroachType = ME_IgnoreWhenEncroach;
        NumMovers++;
    }
    foreach Mgr.AllActors(class'Triggers', t)
    {
        if (NumTrigs >= MAX_TRIGS)
            break;
        if (!ProxyClass(t) || !SafeEvent(t.Event))
            continue;
        Kept.Trigs[NumTrigs] = t;
        bTrigIn[NumTrigs] = 0;
        bVisit[NumTrigs] = 0;
        bDoorTrig[NumTrigs] = 0;
        bTrigOn[NumTrigs] = Works(t);
        foreach Mgr.AllActors(class'Mover', m, t.Event)
            if (!m.IsA('GridMover'))
                bDoorTrig[NumTrigs] = 1;
        NumTrigs++;
    }
    FindScales();
    Mgr.LogMsg("world sync: "$NumMovers$" movers, "$NumTrigs$" triggers the partner can use");
}

// A secret's wall or another way that opens once: a player standing in its
// way must not turn it back, nothing opens it a second time.
function bool OpensForGood(Mover m)
{
    local Trigger t;

    if (m.InitialState != 'TriggerOpenTimed' || !m.bTriggerOnceOnly
        || (m.MoverEncroachType != ME_StopWhenEncroach && m.MoverEncroachType != ME_ReturnWhenEncroach))
        return false;
    if (m.NumKeys > 2)
        return true;
    if (m.Tag != '')
        foreach Mgr.AllActors(class'Trigger', t)
            if (t.Event == m.Tag && (t.IsA('spellTrigger') || t.IsA('LumosTrigger')))
                return true;
    return false;
}

function bool AtEnd(int i, Mover m)
{
    return !m.bInterpolating && m.KeyNum != 0 && int(m.KeyNum) == int(Last[i]);
}

// The partner gets every changed mover again (a gap in the connection: the
// newer change counts).
function LinkReset()
{
    local int i;

    for (i = 0; i < NumMovers; i++)
        SentGen[i] = 0;
}

// The partner has come to this map (joined, loaded, followed): the host's
// world counts. The host tells every mover once, the guest keeps nothing
// of its own against it.
function Meet()
{
    local int i;

    for (i = 0; i < NumMovers; i++)
    {
        if (Mgr.bIsHost)
            Gen[i] = Max(1, Gen[i]);
        else if (!bMet)
            Gen[i] = 0;
        SentGen[i] = 0;
    }
    bMet = true;
}

// bHear: what they say counts (one who has just played a match may be done
// before we know it).
function bool PartnerHere(optional bool bHear)
{
    return Mgr.bConnected && Mgr.RemoteMap == Mgr.MapName()
        && Mgr.Level.TimeSeconds - Mgr.LastRecvTime < 2.0
        && !Match.Playing() && (bHear || (!Match.Watching() && CoopExtMain(Mgr.Ext).Session.SameWorld()));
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
        Meet();
    bPartnerHere = here;
    LateTick();
    ScaleTick(here);
    ScanMovers(here);
    if (here && CoopExtMain(Mgr.Ext).Session.PlaceCounts())
        TriggerTick();
}

// ---------------------------------------------------------------------------
// Movers
// ---------------------------------------------------------------------------

// What a change is: another keyframe, moving or not, and at rest the place
// (a crate stops anywhere).
function bool Changed(int i, Mover m)
{
    local int k;
    local vector L;
    local rotator R;

    k = m.KeyNum + 256 * m.PrevKeyNum + 65536 * int(m.bInterpolating);
    L = m.Location;
    R = m.Rotation;
    if (k == SigKey[i] && (m.bInterpolating || (int(L.X) == int(SigLoc[i].X) && int(L.Y) == int(SigLoc[i].Y) && int(L.Z) == int(SigLoc[i].Z)
        && ((R.Pitch - SigRot[i].Pitch) & 65535) == 0 && ((R.Yaw - SigRot[i].Yaw) & 65535) == 0 && ((R.Roll - SigRot[i].Roll) & 65535) == 0)))
        return false;
    SigKey[i] = k;
    SigLoc[i] = L;
    SigRot[i] = R;
    return true;
}

function ScanMovers(bool here)
{
    local int i, sent;
    local Mover m;

    for (i = 0; i < NumMovers; i++)
    {
        m = Kept.MoverAt(i);
        if (m == None || m.bDeleteMe)
            continue;
        Arriving(i, m);
        if (GridMover(m) != None)
            PushEnd(i, GridMover(m));
        if (bHeld[i] != 0)
            LetPush(i, m);
        if (bSettle[i] != 0)
        {
            // our glide to the partner's place: not a change of ours
            if (m.bInterpolating && m.KeyNum == SettleKey[i] && m.PrevKeyNum == SettleKey[i])
                continue;
            if (HeldUp(i, m))
                continue;
            bSettle[i] = 0;
            // (another keyframe: something moved it on within our glide, and
            // one that takes no time is there already)
            if (!m.bInterpolating && (m.KeyNum == SettleKey[i] || m.IsA('GridMover')))
            {
                m.KeyNum = SettleKey[i];
                m.PrevKeyNum = SettlePrev[i];
                if (VSize(RestAt[i] - m.Location) < 2.0)
                    bRestDue[i] = 0;
                Changed(i, m);
                continue;
            }
            // (it is on its way again already: a change)
        }
        if (bRestDue[i] != 0 && StillDue(i, m))
            continue;
        RunOn(i, m);
        if (Changed(i, m) && (bFollows[i] == 0 || !Runs(i, m)))
        {
            if (TurnedBack(i, m))
                KeepGoing(i, m);
            else
                Gen[i]++;
        }
        if (here && Gen[i] != SentGen[i] && sent < SEND_BATCH && Mgr.LinkHasRoom())
        {
            SendMover(i);
            sent++;
        }
    }
}

// A lift that comes down on our player stops there, while it is down in the
// partner's game. It goes on once our player has stepped aside.
function bool HeldUp(int i, Mover m)
{
    if (m.bInterpolating || m.KeyNum != SettleKey[i] || m.IsA('GridMover')
        || VSize(m.BasePos + m.KeyPos[m.KeyNum] - m.Location) < 2.0)
        return false;
    if (VSize(Mgr.Player.Location - HeldUpAt[i]) > STEP_ASIDE)
        Settle(i, m, SettleKey[i], SettlePrev[i]);
    return true;
}

// Glides to its keyframe key in SETTLE_TIME.
function Settle(int i, Mover m, int key, int prev)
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
    HeldUpAt[i] = Mgr.Player.Location;
}

// A crate on its way to where the partner's game has it: pushed again halfway
// (the game itself allows no push then), it would set off from there and never
// again stand in its track.
function HoldPush(int i, Mover m, bool bMoving)
{
    bHeld[i] = 1;
    bStopped[i] = byte(!bMoving);
    HeldAt[i] = Mgr.Level.TimeSeconds;
    m.Disable('Bump');
}

function LetPush(int i, Mover m)
{
    if (m.bInterpolating || bSettle[i] != 0 || bRestDue[i] != 0)
    {
        HeldAt[i] = Mgr.Level.TimeSeconds;
        m.Disable('Bump');      // (its own state may just have allowed it)
        return;
    }
    if (bStopped[i] == 0 && bPartnerHere && Mgr.Level.TimeSeconds - HeldAt[i] < HELD_FOR)
        return;
    bHeld[i] = 0;
    m.Enable('Bump');
}

// A crate that could not be put where the partner has it, because our player
// stands there. True: it is not looked at any further now.
function bool StillDue(int i, Mover m)
{
    if (VSize(RestAt[i] - m.Location) < 2.0 || (m.bInterpolating && Mgr.bIsHost))
    {
        bRestDue[i] = 0;
        return false;
    }
    // the guest cannot push it from where it only stands in their own game
    // (GridMover.Tick ends the push)
    m.bInterpolating = false;
    if (Mgr.Level.TimeSeconds > RetryAt[i])
    {
        RetryAt[i] = Mgr.Level.TimeSeconds + RETRY_EVERY;
        if (PutCrate(m, RestAt[i]))
        {
            bRestDue[i] = 0;
            // (the partner may have been told the old place meanwhile)
            if (Mgr.bIsHost || bGoesBack[i] != 0)
                Gen[i]++;
            bGoesBack[i] = 0;
        }
        else if (Mgr.bIsHost && !StandsAt(m, RestAt[i], Mgr.Player, BESIDE))
        {
            // nobody is in the way, it just does not fit. Stopped on its way
            // there it goes back to where that push began
            if (bGoesBack[i] == 0 && GridMover(m) != None && VSize(m.Location - PushFrom[i]) > 2.0
                && StepFrom(GridMover(m), m.Location, PushFrom[i]) && Abs(PushFrom[i].Z - m.Location.Z) < 8.0)
            {
                bGoesBack[i] = 1;
                RestAt[i] = PushFrom[i];
                Changed(i, m);
                return true;
            }
            // (not there either: ours counts)
            Mgr.LogMsg("world sync: "$MName[i]$" does not fit at "$VecText(RestAt[i])$", stays at "$VecText(m.Location));
            bRestDue[i] = 0;
            bGoesBack[i] = 0;
            Gen[i]++;
        }
    }
    Changed(i, m);
    return true;
}

// Our own push of a crate ended. In the game alone nobody can stand in front
// of it; with two it stops at the other player, off its track, and no later
// push brings it back on. So it goes back to where that push began.
function PushEnd(int i, GridMover g)
{
    local Pawn p;
    local vector way;

    if (g.bInterpolating)
    {
        bOurPush[i] = byte(bFollows[i] == 0 && bSettle[i] == 0);
        if (bSettle[i] == 0)
            PushFrom[i] = g.OldPos;
        PushTo[i] = g.BasePos + g.KeyPos[g.KeyNum];
        return;
    }
    if (bOurPush[i] == 0)
        return;
    bOurPush[i] = 0;
    way = (PushTo[i] - g.Location) * vect(1,1,0);
    if (VSize(way) < 2.0 || Abs(g.Location.Z - PushFrom[i].Z) > 8.0)
        return;
    foreach Mgr.RadiusActors(class'Pawn', p, 400, g.Location)
    {
        if ((p != Mgr.Player && p != Mgr.Puppet) || !StandsAt(g, g.Location + Normal(way) * 8.0, p, 0))
            continue;
        Mgr.LogMsg("world sync: "$MName[i]$" ran into a player, goes back");
        RestAt[i] = PushFrom[i];
        RetryAt[i] = 0;
        bRestDue[i] = 1;
        bGoesBack[i] = 1;
        HoldPush(i, g, false);
        return;
    }
}

// How far m's shape reaches from its location that way. (Its CollisionRadius
// says little: one crate has 384 and is a fifth of that.) 0: not found.
function float Reach(Mover m, vector way)
{
    local Actor a;
    local vector hit, n;
    local float r;

    // (from outside: a trace that starts within the shape does not see it,
    // and one from too far off ends at a wall)
    for (r = 16; r <= 512; r += 16)
        foreach Mgr.Player.TraceActors(class'Actor', a, hit, n, m.Location, m.Location + way * r)
            if (a == m && (n Dot way) > 0.5 && VSize(hit - m.Location) > 1.0)
                return VSize(hit - m.Location);
    return 0;
}

function Measure(int i, Mover m)
{
    local vector X, Y, Z;

    bMeasured[i] = 1;
    GetAxes(m.Rotation, X, Y, Z);
    BoxHi[i].X = Reach(m, X);
    BoxHi[i].Y = Reach(m, Y);
    BoxHi[i].Z = Reach(m, Z);
    BoxLo[i].X = -Reach(m, -X);
    BoxLo[i].Y = -Reach(m, -Y);
    BoxLo[i].Z = -Reach(m, -Z);
    if (BoxHi[i].X > 0 && BoxHi[i].Y > 0 && BoxHi[i].Z > 0 && BoxLo[i].X < 0 && BoxLo[i].Y < 0 && BoxLo[i].Z < 0)
        return;
    BoxHi[i].X = m.CollisionRadius;
    BoxHi[i].Y = m.CollisionWidth;      // (a plank is longer than it is wide)
    if (BoxHi[i].Y <= 0)
        BoxHi[i].Y = m.CollisionRadius;
    BoxHi[i].Z = m.CollisionHeight;
    BoxLo[i] = -BoxHi[i];
}

// p stands where m would be, or as near to it as that.
function bool StandsAt(Mover m, vector at, Actor p, float near)
{
    local vector D;
    local float r, h;
    local int i;

    i = FindMover(string(m.Name));
    if (i < 0)
        return false;
    if (bMeasured[i] == 0)
        Measure(i, m);
    D = (p.Location - at) << m.Rotation;
    r = p.CollisionRadius + near;
    h = p.CollisionHeight + near;
    return D.X > BoxLo[i].X - r && D.X < BoxHi[i].X + r && D.Y > BoxLo[i].Y - r && D.Y < BoxHi[i].Y + r
        && D.Z > BoxLo[i].Z - h && D.Z < BoxHi[i].Z + h;
}

// False: somebody is in the way.
function bool PutCrate(Mover m, vector at)
{
    local Mover lead, next;
    local bool bCollided, bPut;

    if (StandsAt(m, at, Mgr.Player, 0))
        return false;
    // refused by the engine all the same, it stops alone and not its whole
    // group
    lead = m.Leader;
    next = m.Follower;
    bCollided = m.bCollideWorld;
    m.Leader = m;
    m.Follower = None;
    // the host sees whether there is room at all; but where it only touches
    // a wall or the floor the engine puts it up to 50 units aside, off its
    // track: so then exactly there, without that
    bPut = !Mgr.bIsHost || m.SetLocation(at);
    if (bPut && (!Mgr.bIsHost || VSize(m.Location - at) > 0.5))
    {
        m.bCollideWorld = false;
        bPut = m.SetLocation(at);
        m.bCollideWorld = bCollided;
    }
    m.Leader = lead;
    m.Follower = next;
    return bPut;
}

// Host: a crate goes one push at a time (or falls, or is back at its start).
function bool OneStep(int i, GridMover g, bool bMoving, vector op, vector loc, vector tgt)
{
    local vector at;

    at = g.Location;
    if (bRestDue[i] != 0)
        at = RestAt[i];
    if (!bMoving)
    {
        // (what else a crate at rest says is from an earlier push)
        if (VSize(loc - at) < 2.0)
            return true;
        op = loc;
        tgt = loc;
    }
    if ((bMoving || VSize(loc - g.BasePos) > CRATE_GLIDE)
        && !(StepFrom(g, at, op) && StepFrom(g, at, loc) && StepFrom(g, at, tgt)))
        return false;
    if (Mgr.Level.TimeSeconds - StepAt[i] > 1.0)
    {
        StepAt[i] = Mgr.Level.TimeSeconds;
        Steps[i] = 0;
    }
    if (Steps[i] >= CRATE_STEPS)
        return false;
    Steps[i]++;
    return true;
}

static function bool StepFrom(GridMover g, vector at, vector v)
{
    return v.Z - at.Z < 64.0 && VSize((v - at) * vect(1,1,0)) < 2.0 * Abs(g.MoveIncrement) + 64.0;
}

// A mover that waits a moment before it starts (DelayTime) starts even if the
// partner's game has set it going meanwhile: from the first keyframe to the
// first keyframe. The game takes that for its last one and never goes on to
// the next (the crab lift in the first dungeon: its sides went up and did not
// fold down). So it gets back where it came from.
//
// One that rests on its way all the same (a save made then) goes on, too: the
// game itself never leaves such a mover there.
function RunOn(int i, Mover m)
{
    if (m.KeyNum == 0 || m.KeyNum != m.PrevKeyNum || int(m.KeyNum) >= int(m.NumKeys) - 1)
        return;
    if (m.bInterpolating)
    {
        if (bFollows[i] != 0 && m.KeyNum == FollowKey[i] && FollowPrev[i] < FollowKey[i])
        {
            Mgr.DebugLog("world sync: "$MName[i]$" started twice, goes on after this");
            m.PrevKeyNum = FollowPrev[i];
        }
        return;
    }
    if (!Mgr.bIsHost || m.Class != class'Mover' || !m.IsInState('TriggerToggle') || m.bDelaying)
        return;
    Mgr.LogMsg("world sync: "$MName[i]$" had stopped on its way, goes on");
    bFollows[i] = 0;
    AdoptAt[i] = -100;
    bTaken[i] = 1;
    if (m.MoveTimes[m.KeyNum] > 0)
        m.InterpolateTo(m.KeyNum + 1, m.MoveTimes[m.KeyNum]);
    else
        m.InterpolateTo(m.KeyNum + 1, m.MoveTime);
}

// It only follows a movement of the partner's game, and this is that movement
// coming to its end or on to the next keyframe: they say so themselves. (Said
// by us, it could reach them a moment too early and stop it there.)
function bool Runs(int i, Mover m)
{
    if (!m.bInterpolating)
    {
        bFollows[i] = 0;
        return m.KeyNum == FollowKey[i];
    }
    if (m.PrevKeyNum == FollowKey[i] && int(m.KeyNum) - int(m.PrevKeyNum) == int(FollowKey[i]) - int(FollowPrev[i]))
    {
        FollowPrev[i] = m.PrevKeyNum;
        FollowKey[i] = m.KeyNum;
        return true;
    }
    bFollows[i] = 0;
    return false;
}

// A door that opens and shuts in turn: what moved it in the partner's game
// (a scene both see, a puzzle both solve) happens here a moment later too,
// and would shut it again.
//
// One that opens once never goes back, however late our own event comes (sent
// to it at its last place, it would go all the way back and stay there).
function bool TurnedBack(int i, Mover m)
{
    local float late;

    if (m.InitialState == 'TriggerOpenTimed' && m.bTriggerOnceOnly && !m.IsA('ElevatorMover'))
        return m.KeyNum < FollowKey[i];
    if (m.KeyNum == FollowKey[i] || !m.IsInState('TriggerToggle'))
        return false;
    late = Mgr.Level.TimeSeconds - AdoptAt[i];
    return late < TWICE || (late < TWICE_ONCE && MovesOnce(i, m));
}

// Only one thing on this map moves it, and that works once.
function bool MovesOnce(int i, Mover m)
{
    local Actor a;
    local int k, n;

    if (bOnce[i] == 0)
    {
        foreach Mgr.AllActors(class'Actor', a)
        {
            if (Dispatcher(a) != None)
            {
                for (k = 0; k < ArrayCount(Dispatcher(a).OutEvents); k++)
                    if (Dispatcher(a).OutEvents[k] == m.Tag)
                        n += 2;
            }
            else if (RoundRobin(a) != None)
            {
                for (k = 0; k < ArrayCount(RoundRobin(a).OutEvents); k++)
                    if (RoundRobin(a).OutEvents[k] == m.Tag)
                        n += 2;
            }
            else if (a.Event == m.Tag)
            {
                n++;
                if (!(Trigger(a) != None && Trigger(a).bTriggerOnceOnly) && !(Counter(a) != None && !Counter(a).bResetWhenDone))
                    n++;
            }
        }
        bOnce[i] = 1 + byte(n != 1);
    }
    return bOnce[i] == 1;
}

// A mover that follows the partner's game does not tell what waits for its
// arrival (cage doors that open once the lift is up); if the partner's game
// has not done that either, the host does it now.
function Arriving(int i, Mover m)
{
    local Mover o;
    local int k;

    if (m.KeyNum != 0)
        bMovedYet[i] = 1;
    if (!AtEnd(i, m))
    {
        bAtEnd[i] = 0;
        ArriveAt[i] = 0;
        return;
    }
    if (bAtEnd[i] == 0)
    {
        bAtEnd[i] = 1;
        if (Mgr.bIsHost && bTaken[i] != 0 && m.Event != '')
            ArriveAt[i] = Mgr.Level.TimeSeconds + ARRIVE_TIME;
        bTaken[i] = 0;
    }
    if (ArriveAt[i] == 0 || Mgr.Level.TimeSeconds < ArriveAt[i])
        return;
    ArriveAt[i] = 0;
    foreach Mgr.AllActors(class'Mover', o, m.Event)
    {
        k = FindMover(string(o.Name));
        if (k < 0 || bMovedYet[k] != 0 || o.KeyNum != 0 || o.bInterpolating || o.bDelaying || !o.IsInState(o.InitialState)
            || (o.InitialState != 'TriggerToggle' && o.InitialState != 'TriggerOpenTimed'))
            continue;
        Mgr.LogMsg("world sync: "$MName[i]$" is there, "$MName[k]$" had not followed");
        o.Trigger(m, Mgr.Player);
    }
}

// The lift that carries a (its place on the map is on it), while it still
// has to go; -1: none.
function int LiftOf(Actor a)
{
    local int i;
    local Mover m;

    Build();
    if (a.Tag != '' && a.Tag != a.Class.Name)
        for (i = 0; i < NumMovers; i++)
        {
            m = Kept.MoverAt(i);
            if (m != None && m.AttachTag == a.Tag && !AtEnd(i, m))
                return i;
        }
    return -1;
}

function bool LiftIsUp(int i)
{
    local Mover m;

    m = Kept.MoverAt(i);
    return m == None || AtEnd(i, m);
}

// ---------------------------------------------------------------------------
// Scales: two platforms, one goes up as the other goes down
// ---------------------------------------------------------------------------

// On the map the one who stands on the upper platform sends it down. With two
// players that never ends. So the host looks who stands where: both on one
// side, it goes down; one on each, it stands level.
function FindScales()
{
    local int i, k;
    local Mover a, b;
    local float za, zb;

    for (i = 0; i < NumMovers; i++)
    {
        a = Kept.MoverAt(i);
        if (ElevatorMover(a) == None || a.InitialState != 'TriggerControl' || a.Tag == '' || Last[i] != 2)
            continue;
        za = a.KeyPos[2].Z - a.KeyPos[0].Z;
        for (k = i + 1; k < NumMovers && za != 0; k++)
        {
            b = Kept.MoverAt(k);
            if (ElevatorMover(b) == None || b.Tag != a.Tag || Last[k] != 2)
                continue;
            zb = b.KeyPos[2].Z - b.KeyPos[0].Z;
            if (za * zb >= 0 || NumScales >= ArrayCount(ScaleTag))
                continue;
            ScaleTag[NumScales] = a.Tag;
            ScaleA[NumScales] = i;
            ScaleB[NumScales] = k;
            ScaleDown[NumScales] = 2 * byte(za < 0);
            NumScales++;
            HoldScale(a.Tag);
            Mgr.LogMsg("world sync: "$a.Tag$" is a pair of scales");
            break;
        }
    }
}

// The triggers on the platforms no longer count, but can still be switched
// off (then the scales are part of a riddle that is solved).
function HoldScale(name scale)
{
    local Trigger t;

    foreach Mgr.AllActors(class'Trigger', t)
        if (t.TriggerType == TT_PlayerProximity && MovesScale(t, scale))
            t.TriggerType = TT_EventOnly;
}

function bool MovesScale(Trigger t, name scale)
{
    local ElevatorTrigger e;

    if (t.Event != '')
        foreach Mgr.AllActors(class'ElevatorTrigger', e, t.Event)
            if (e.Event == scale)
                return true;
    return false;
}

function ScaleTick(bool here)
{
    local int i;
    local bool bA, bB;
    local byte want;
    local Mover a, b;
    local Trigger t;
    local ElevatorMover e;
    local bool bOff;

    if (NumScales == 0 || (here && !Mgr.bIsHost) || Mgr.InCutscene())
        return;
    for (i = 0; i < NumScales; i++)
    {
        a = Kept.MoverAt(ScaleA[i]);
        b = Kept.MoverAt(ScaleB[i]);
        if (a == None || b == None)
            continue;
        bA = StandsOn(a, Mgr.Player.Location) || (here && StandsOn(a, Mgr.RLoc));
        bB = StandsOn(b, Mgr.Player.Location) || (here && StandsOn(b, Mgr.RLoc));
        if (!bA && !bB)
            continue;
        want = 1;
        if (!bB)
            want = ScaleDown[i];
        else if (!bA)
            want = 2 - ScaleDown[i];
        if (a.KeyNum == want && b.KeyNum == want)
            continue;
        bOff = false;
        foreach Mgr.AllActors(class'Trigger', t)
            if (!t.bInitiallyActive && MovesScale(t, ScaleTag[i]))
                bOff = true;
        if (bOff)
            continue;
        foreach Mgr.AllActors(class'ElevatorMover', e, ScaleTag[i])
            if (!e.bInterpolating && e.KeyNum != want)
                e.MoveKeyframe(want, SCALE_TIME);
    }
}

function bool StandsOn(Mover m, vector v)
{
    local vector d;

    d = v - m.Location;
    d.Z -= Mgr.Player.CollisionHeight;
    return Abs(d.Z - 20) < 60 && VSize(d * vect(1,1,0)) < m.CollisionRadius + Mgr.Player.CollisionRadius;
}

function KeepGoing(int i, Mover m)
{
    Mgr.DebugLog("world sync: "$MName[i]$" moves on as in the partner's game");
    m.OldPos = m.Location;
    m.OldRot = m.Rotation;
    m.PrevKeyNum = FollowPrev[i];
    m.KeyNum = FollowKey[i];
    m.PhysAlpha = 0;
    if (!m.bInterpolating)
    {
        // it has turned back already
        m.PhysRate = 1.0 / SETTLE_TIME;
        m.SetPhysics(PHYS_MovingBrush);
        m.bInterpolating = true;
    }
    bFollows[i] = 1;
    AdoptAt[i] = -100;
    bTaken[i] = 1;
    Changed(i, m);
}

function SendMover(int i)
{
    local Mover m;
    local string moving;
    local vector from;
    local rotator fromRot;

    m = Kept.MoverAt(i);
    SentGen[i] = Gen[i];
    moving = "0";
    // where its movement began: at rest that is old, or was never set
    from = m.Location;
    fromRot = m.Rotation;
    if (m.bInterpolating)
    {
        moving = "1";
        from = m.OldPos;
        fromRot = m.OldRot;
    }
    Mgr.SendPeer("MV|"$MName[i]$"|"$Gen[i]$"|"$m.KeyNum$"|"$m.PrevKeyNum$"|"$moving
        $"|"$int(m.PhysAlpha * 1000)$"|"$int(m.PhysRate * 1000)
        $"|"$VecText(from)$"|"$RotText(fromRot)
        $"|"$VecText(m.Location)$"|"$RotText(m.Rotation)
        $"|"$VecText(m.BasePos + m.KeyPos[m.KeyNum]));
}

static function string VecText(vector v)
{
    return Whole(v.X)$","$Whole(v.Y)$","$Whole(v.Z);
}

// The nearest whole number. (Cut off, a crate crept a unit further with every
// push, into the wall or floor at last, and the push then threw it aside.)
static function int Whole(float f)
{
    if (f < 0)
        return int(f - 0.5);
    return int(f + 0.5);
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

// Many lifts have more places than their NumKeys says: their triggers name
// them.
function int LastKey(Mover m)
{
    local ElevatorTrigger t;
    local int last;

    last = int(m.NumKeys) - 1;
    if (ElevatorMover(m) != None && m.Tag != '')
        foreach Mgr.AllActors(class'ElevatorTrigger', t)
            if (t.Event == m.Tag)
                last = Max(last, t.GotoKeyframe);
    return Clamp(last, 0, 7);
}

// A place the partner names for a mover must lie on that mover's own path
// (the box around its keyframes); a crate anywhere near where it started.
function bool OnPath(Mover m, vector v, int last)
{
    local vector lo, hi, p;
    local int k;
    local float margin;

    if (m.IsA('GridMover'))
        return VSize(v - m.BasePos) <= CRATE_REACH;
    lo = m.BasePos + m.KeyPos[0];
    hi = lo;
    for (k = 1; k <= last; k++)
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

// What the partner says of this world counts (what we say: PartnerHere).
function bool Hears()
{
    return PartnerHere(true) && !Match.Watching();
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
    if (!PartnerHere(true))
        return true;
    // (before the first of theirs: Meet forgets what we had)
    if (!Mgr.bIsHost && !bMet)
        Meet();
    Tokens = FMin(MV_BURST, Tokens + (Mgr.Level.TimeSeconds - TokensAt) * MV_RATE);
    TokensAt = Mgr.Level.TimeSeconds;
    if (Tokens < 1)
        return true;
    Tokens -= 1;
    i = FindMover(parts[3]);
    if (i < 0)
        return true;
    m = Kept.MoverAt(i);
    if (m == None || m.bDeleteMe)
        return true;
    g = int(parts[4]);
    if (g <= 0 || g > Gen[i] + 100000 || g < Gen[i] || (g == Gen[i] && Mgr.bIsHost))
        return true;
    key = Clamp(int(parts[5]), 0, Last[i]);
    prev = Clamp(int(parts[6]), 0, Last[i]);
    alpha = FClamp(class'CoopManager'.static.PeerFloat(parts[8], 1000) / 1000.0, 0.0, 1.0);
    rate = FClamp(class'CoopManager'.static.PeerFloat(parts[9], 200000) / 1000.0, 0.005, 200.0);
    if (!ParseVec(parts[10], op) || !ParseRot(parts[11], orot) || !ParseVec(parts[12], loc)
        || !ParseRot(parts[13], lrot) || !ParseVec(parts[14], tgt))
        return true;
    if (!OnPath(m, op, Last[i]) || !OnPath(m, loc, Last[i]) || !OnPath(m, tgt, Last[i]))
    {
        if (!bBadLogged)
        {
            bBadLogged = true;
            Mgr.LogMsg("world sync: ignored a mover place off its path ("$MName[i]$": "$VecText(op)$" / "$VecText(loc)$" / "$VecText(tgt)$")");
        }
        return true;
    }
    if (Mgr.bIsHost && (!MayMove(m) || (GridMover(m) != None && !OneStep(i, GridMover(m), parts[7] == "1", op, loc, tgt))))
    {
        Gen[i] = g + 1;   // ours counts
        bFollows[i] = 0;  // ... and we say where it ends
        return true;
    }
    Gen[i] = g;
    SentGen[i] = g;
    Adopt(i, m, key, prev, parts[7] == "1", alpha, rate, op, orot, loc, lrot, tgt);
    Changed(i, m);
    return true;
}

// The partner's figure is within reach of that place (for the host: and does
// not jump about the map to be near everything).
function bool GuestNear(vector at, float reach)
{
    if (bPlaceSure)
        return true;
    if (VSize(at - Mgr.RLoc) >= reach)
        return false;
    if (CoopExtMain(Mgr.Ext).Session.PlaceCounts())
        return true;
    bDoubted = true;
    return false;
}

// What stands on the map changed (OB, CT). Said while the guest jumps about
// too much, it counts when they have stayed on their feet long enough since:
// refused for good, the two games would stay different.
function bool ThingMessage(out string parts[24], int n)
{
    local int i, j;
    local string s;

    if (parts[2] != "OB" && parts[2] != "CT")
        return false;
    bDoubted = false;
    CoopExtMain(Mgr.Ext).ThingSaid(parts, n);
    if (!bDoubted || bPlaceSure)
        return true;
    s = parts[2];
    for (i = 3; i < n; i++)
        s = s$"|"$parts[i];
    j = -1;
    for (i = 0; i < ArrayCount(LateWord); i++)
    {
        if (LateWord[i] == s)
            j = i;
        else if (LateWord[i] == "" && j < 0)
            j = i;
    }
    if (j >= 0)
    {
        LateWord[j] = s;
        LateJumps[j] = Mgr.Ext.PeerJumps();
    }
    else
        Refuse(s);
    return true;
}

function Refuse(string word)
{
    CoopExtMain(Mgr.Ext).Obstacles.Refuse(word);
    CoopExtMain(Mgr.Ext).Counts.Refuse(word);
}

function LateTick()
{
    local int i, n;
    local string f[24];

    for (i = 0; i < ArrayCount(LateWord); i++)
    {
        if (LateWord[i] == "")
            continue;
        if (LateJumps[i] == Mgr.Ext.PeerJumps())
        {
            if (!CoopExtMain(Mgr.Ext).Session.PlaceCounts())
                continue;
            n = class'CoopManager'.static.StrSplit("||"$LateWord[i]$"|", "|", f);
            bDoubted = false;
            bPlaceSure = true;
            CoopExtMain(Mgr.Ext).ThingSaid(f, n);
            bPlaceSure = false;
        }
        else
            Refuse(LateWord[i]);
        LateWord[i] = "";
    }
}

// Host: the guest moves m. Near to it: always. From afar something must lead
// to it (a switch, a scene); what we cannot explain is limited, not refused:
// a chain of events may end long after the guest has walked on.
function bool MayMove(Mover m)
{
    local float now;

    if (GuestNear(m.Location, SET_OFF_REACH) || GuestNear(m.BasePos, SET_OFF_REACH))
        return true;
    now = Mgr.Level.TimeSeconds;
    if (FarAt > now)
        FarAt = 0;
    FarTokens = FMin(FAR_BURST, FarTokens + (now - FarAt) * FAR_RATE);
    FarAt = now;
    if (FarTokens < 1)
        return false;
    if (m.Tag != '' && m.Tag != m.Class.Name && PeerCanSetOff(m.Tag))
        FarTokens -= 0.1;
    else
        FarTokens -= 1;
    return true;
}

// Takes over the partner's mover state. Moving: the same movement from the
// same start, a bit further on (the way over the network). At rest: glides
// there in SETTLE_TIME.
// A lift on its way goes from keyframe to keyframe until it stands at the last
// one: put beyond that, it would go on without end.
static function KeepOnWay(ElevatorMover e, int key)
{
    if (!e.bMoveKey && ((e.MoveDirection > 0 && key > e.NextKeyNum) || (e.MoveDirection < 0 && key < e.NextKeyNum)))
        e.NextKeyNum = key;
}

function Adopt(int i, Mover m, int key, int prev, bool bMoving, float alpha, float rate,
    vector op, rotator orot, vector loc, rotator lrot, vector tgt)
{
    local bool bFar;

    // a crate's target is where the push sends it, not a fixed keyframe; at
    // rest it stands where it stands (its keyframe 0 stays where it began)
    if (m.IsA('GridMover'))
    {
        bFar = VSize(loc - m.Location) > CRATE_GLIDE || Abs(loc.Z - m.Location.Z) > 8.0;
        bRestDue[i] = byte(!bMoving);
        bGoesBack[i] = 0;
        RestAt[i] = loc;
        if (!bMoving)
            tgt = loc;
        else if (bFar)
            PutCrate(m, loc);
        m.KeyPos[key] = tgt - m.BasePos;
        HoldPush(i, m, bMoving);
    }
    if (ElevatorMover(m) != None)
        KeepOnWay(ElevatorMover(m), key);
    bSettle[i] = 0;
    bFollows[i] = byte(bMoving);
    FollowKey[i] = key;
    FollowPrev[i] = prev;
    AdoptAt[i] = Mgr.Level.TimeSeconds;
    bTaken[i] = 1;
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
        bRestDue[i] = 0;
        m.KeyNum = key;
        m.PrevKeyNum = prev;
        return;
    }
    if (!bFar && VSize(m.BasePos + m.KeyPos[key] - loc) < 4.0)
    {
        Settle(i, m, key, prev);
        return;
    }
    // stopped between keyframes, or a crate that is far off
    if (bFar)
    {
        m.bInterpolating = false;
        PutCrate(m, loc);
    }
    else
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
        || a.IsA('giveTrigger') || (a.IsA('SpecialEvent') && !a.IsA('Sound_FX')) || a.IsA('TriggerTurnOnAllSpells') || a.IsA('CardLockTrigger')
        || a.IsA('StarsTrigger') || a.IsA('GiveHousePoints') || a.IsA('PlayerPawn');
}

// Everything the event reaches (through dispatchers, counters and what the
// targets fire in turn, a few steps deep) acts on the world.
function bool SafeEvent(name ev)
{
    local int i;

    if (ev == '')
        return false;
    if (SafeLevel != Mgr.Level)
    {
        SafeLevel = Mgr.Level;
        NumSafe = 0;
    }
    for (i = 0; i < NumSafe; i++)
        if (SafeName[i] == ev)
            return bSafe[i] != 0;
    i = int(FollowEvent(ev));
    if (NumSafe < ArrayCount(SafeName))
    {
        SafeName[NumSafe] = ev;
        bSafe[NumSafe++] = byte(i);
    }
    return i != 0;
}

// Everything that follows from ev. Each event is looked at once: on a map
// with long chains the ways through them are countless.
function bool FollowEvent(name ev)
{
    local Actor a;
    local name Todo[64];
    local int i, k, n;

    Todo[n++] = ev;
    for (i = 0; i < n; i++)
        foreach Mgr.AllActors(class'Actor', a, Todo[i])
        {
            if (OnlySwitched(a))
                continue;
            if (LocalOnly(a) || !AddTodo(Todo, n, a.Event))
                return false;
            if (Dispatcher(a) != None)
            {
                for (k = 0; k < ArrayCount(Dispatcher(a).OutEvents); k++)
                    if (!AddTodo(Todo, n, Dispatcher(a).OutEvents[k]))
                        return false;
            }
            else if (RoundRobin(a) != None)
                for (k = 0; k < ArrayCount(RoundRobin(a).OutEvents); k++)
                    if (!AddTodo(Todo, n, RoundRobin(a).OutEvents[k]))
                        return false;
        }
    return true;
}

// A spell's target that is switched on or off: what it leads to waits for the
// spell (the Whomping Willow's knot, the spider pit).
static function bool OnlySwitched(Actor a)
{
    return a.IsA('spellTrigger') && (a.InitialState == 'OtherTriggerTurnsOn' || a.InitialState == 'OtherTriggerTurnsOff')
        && !Trigger(a).bDoActionWhenTriggered && !Trigger(a).bSendEventOnEvent;
}

// The guest is near something that leads to ev, or nothing the map places
// anywhere does (a cutscene's script). bOnMap: only what the map places counts.
function bool PeerCanSetOff(name ev, optional bool bOnMap)
{
    local int i, r;
    local bool bBefore;

    // (each look goes through the whole map: a flood of messages costs one)
    for (i = 0; i < ArrayCount(NearTag); i++)
        if (!bPlaceSure && NearTag[i] == ev && Abs(Mgr.Level.TimeSeconds - NearAt[i]) < 0.25)
            break;
    if (bPlaceSure)
        r = LookNear(ev);
    else if (i == ArrayCount(NearTag))
    {
        bBefore = bDoubted;
        bDoubted = false;
        r = LookNear(ev);
        i = NearNo;
        NearNo = (NearNo + 1) % ArrayCount(NearTag);
        NearTag[i] = ev;
        NearAt[i] = Mgr.Level.TimeSeconds;
        NearIs[i] = r;
        NearDoubt[i] = byte(bDoubted && r != 3);
        bDoubted = bBefore;
    }
    if (!bPlaceSure)
    {
        r = NearIs[i];
        if (NearDoubt[i] != 0)
            bDoubted = true;
    }
    return (r & 1) != 0 || (r == 0 && !bOnMap);
}

function int LookNear(name ev)
{
    local Actor a;
    local name Todo[64];
    local int i, n;
    local bool bFar;

    Todo[n++] = ev;
    for (i = 0; i < n && i < 6; i++)
        foreach Mgr.AllActors(class'Actor', a)
        {
            if (!class'CoopExtCounts'.static.SetsOff(a, Todo[i]))
                continue;
            if (Dispatcher(a) != None || Counter(a) != None || RoundRobin(a) != None)
                AddTodo(Todo, n, a.Tag);
            else if (GuestNear(a.Location, SET_OFF_REACH))
                return 3;
            else
                bFar = true;
        }
    if (bFar)
        return 2;
    return 0;
}

// Something in what follows from ev is for both, something for the one who
// set it off (the rest: SafeEvent). Not where a fight, a lesson or another
// map begins: whoever comes sets that off themselves.
function bool MixedEvent(name ev)
{
    local Actor a;
    local name Todo[64];
    local int i, k, n;
    local bool bWorld;

    if (ev == '' || SafeEvent(ev))
        return false;
    Todo[n++] = ev;
    for (i = 0; i < n; i++)
        foreach Mgr.AllActors(class'Actor', a, Todo[i])
        {
            if (a.IsA('BossEncounterTrigger') || a.IsA('DuelTrigger') || a.IsA('SpellLessonTrigger') || a.IsA('SpellChallengeTrigger')
                || a.IsA('HarryToGoyleTrigger') || a.IsA('TriggerChangeLevel') || a.IsA('M212ChangeLevel') || a.IsA('TriggerEndDemo'))
                return false;
            if (Dispatcher(a) != None)
            {
                for (k = 0; k < ArrayCount(Dispatcher(a).OutEvents); k++)
                    if (!AddTodo(Todo, n, Dispatcher(a).OutEvents[k]))
                        return false;
            }
            else if (!LocalOnly(a))
                bWorld = true;
        }
    return bWorld;
}

// Our player comes to what the partner has set off: their own part of it.
function OwnPart(name ev)
{
    local Actor a;
    local name Todo[64];
    local int i, k, n;

    AddTodo(Todo, n, ev);
    for (i = 0; i < n; i++)
        foreach Mgr.AllActors(class'Actor', a, Todo[i])
        {
            if (Dispatcher(a) != None)
            {
                for (k = 0; k < ArrayCount(Dispatcher(a).OutEvents); k++)
                    AddTodo(Todo, n, Dispatcher(a).OutEvents[k]);
            }
            else if (LocalOnly(a) && (CutScene(a) == None || (!CutScene(a).bPlaying && CutScene(a).nPlayedCount == 0)))
                a.Trigger(Mgr.Player, Mgr.Player);
        }
}

// A cutscene that plays every time follows from ev.
function bool ShowsAgain(name ev)
{
    local Actor a;
    local name Todo[64];
    local int i, k, n;

    AddTodo(Todo, n, ev);
    for (i = 0; i < n; i++)
        foreach Mgr.AllActors(class'Actor', a, Todo[i])
        {
            if (CutScene(a) != None && !CutScene(a).bPlayOnce)
                return true;
            if (Dispatcher(a) != None)
                for (k = 0; k < ArrayCount(Dispatcher(a).OutEvents); k++)
                    AddTodo(Todo, n, Dispatcher(a).OutEvents[k]);
        }
    return false;
}

// The dispatchers among these events send this one twice: over and back.
function bool SentTwice(out name Todo[64], int n, name ev)
{
    local Dispatcher d;
    local int i, k, times;

    for (i = 0; i < n; i++)
        foreach Mgr.AllActors(class'Dispatcher', d, Todo[i])
            for (k = 0; k < ArrayCount(d.OutEvents); k++)
                if (d.OutEvents[k] == ev)
                    times++;
    return times > 0 && (times & 1) == 0;
}

// ev has happened in the partner's game, as it says. What has not come here
// from there happens now. bWorldOnly: without what only the one who set it
// off gets, and without movers and lifts: their places come by themselves
// (MV), and a second event would shut an open door.
function MakeUp(name ev, optional bool bWorldOnly)
{
    local Actor a;
    local name Todo[64];
    local int i, k, n;

    AddTodo(Todo, n, ev);
    for (i = 0; i < n; i++)
        foreach Mgr.AllActors(class'Actor', a, Todo[i])
        {
            if (Dispatcher(a) != None)
            {
                for (k = 0; k < ArrayCount(Dispatcher(a).OutEvents); k++)
                    AddTodo(Todo, n, Dispatcher(a).OutEvents[k]);
                continue;
            }
            if (bWorldOnly)
            {
                if (LocalOnly(a) || ElevatorTrigger(a) != None)
                    continue;
                if (Mover(a) != None && !a.IsA('RotatingMover'))
                {
                    BehindMover(Mover(a));
                    continue;
                }
                if (a.Class.Name == 'Trigger')
                {
                    if (PassesOn(Trigger(a)))
                        AddTodo(Todo, n, a.Event);
                    continue;
                }
            }
            if (a.InitialState == 'OtherTriggerToggles' && SentTwice(Todo, n, Todo[i]))
                continue;
            if (Mover(a) != None && (Mover(a).KeyNum != 0 || a.bInterpolating))
            {
                BehindMover(Mover(a));
                continue;
            }
            if (ElevatorTrigger(a) != None && LiftIsThere(ElevatorTrigger(a)))
                continue;
            if (CutScene(a) != None && (CutScene(a).bPlaying || CutScene(a).nPlayedCount > 0))
                continue;
            if (a.IsA('SecretAreaMarker') && SecretAreaMarker(a).bFound)
                continue;
            Mgr.DebugLog("world: "$a.Name$" had not followed from "$Mgr.RemoteName$"'s game");
            a.Trigger(Mgr.Player, Mgr.Player);
        }
}

// A trigger gets an event: switched as it does itself. True: it sends its
// own on (which the caller follows).
function bool PassesOn(Trigger t)
{
    local Trigger u;
    local bool bSends;

    if (t.InitialState == 'OtherTriggerTurnsOn')
        t.bInitiallyActive = true;
    else if (t.InitialState == 'OtherTriggerTurnsOff')
        t.bInitiallyActive = false;
    bSends = t.Event != '' && t.bInitiallyActive && (t.bDoActionWhenTriggered || t.bSendEventOnEvent);
    if (bSends)
        foreach Mgr.AllActors(class'Trigger', u, t.Event)
            if (u.InitialState == 'OtherTriggerDetermines')
                u.bInitiallyActive = int(t.TellOtherTrigger) == 0;   // TOT_TurnOn
    return bSends;
}

// A spell's target gets an event that switches it.
function SwitchSpell(Trigger t)
{
    if (t.InitialState == 'OtherTriggerTurnsOn')
        t.bInitiallyActive = true;
    else if (t.InitialState == 'OtherTriggerTurnsOff')
        t.bInitiallyActive = false;
    else if (t.InitialState == 'OtherTriggerToggles' && !SafeEvent(t.Event))
        t.bInitiallyActive = !t.bInitiallyActive;   // (the others: CoopExtObstacles, OA)
    else
        return;
    t.bProjTarget = t.bInitiallyActive;
}

// A mover whose place comes from the partner's game (MV) never tells here
// that it has arrived. What waits for that and has no sync of its own; doing
// it twice changes nothing.
function BehindMover(Mover m)
{
    local Actor a;

    if (m.Event == '')
        return;
    foreach Mgr.AllActors(class'Actor', a, m.Event)
        if ((a.IsA('SpongifyPad') && a.IsInState('stateWaitForEvent')) || a.IsA('DD39Adv6PigDirector'))
            a.Trigger(m, Mgr.Player);
        else if (a.IsA('spellTrigger') && a.InitialState != 'OtherTriggerToggles')
            SwitchSpell(Trigger(a));
}

// ev has happened in the host's game and all it does to the world comes from
// there: the switches it turns here.
function SwitchAsAfter(name ev)
{
    local Actor a;
    local name Todo[64];
    local int i, k, n;

    AddTodo(Todo, n, ev);
    for (i = 0; i < n; i++)
        foreach Mgr.AllActors(class'Actor', a, Todo[i])
        {
            if (Dispatcher(a) != None)
            {
                for (k = 0; k < ArrayCount(Dispatcher(a).OutEvents); k++)
                    AddTodo(Todo, n, Dispatcher(a).OutEvents[k]);
            }
            else if (Mover(a) != None)
                BehindMover(Mover(a));
            else if (a.IsA('spellTrigger'))
            {
                // (off for a scene and on again)
                if (a.InitialState != 'OtherTriggerToggles' || !SentTwice(Todo, n, Todo[i]))
                    SwitchSpell(Trigger(a));
            }
            else if (a.Class.Name == 'Trigger' && PassesOn(Trigger(a)))
                AddTodo(Todo, n, a.Event);
        }
}

function bool LiftIsThere(ElevatorTrigger t)
{
    local ElevatorMover m;

    if (t.Event != '')
        foreach Mgr.AllActors(class'ElevatorMover', m, t.Event)
            if (int(m.KeyNum) != t.GotoKeyframe && !m.bInterpolating)
                return false;
    return true;
}

// False: too many to follow.
static function bool AddTodo(out name Todo[64], out int n, name ev)
{
    local int i;

    if (ev == '')
        return true;
    for (i = 0; i < n; i++)
        if (Todo[i] == ev)
            return true;
    if (n >= ArrayCount(Todo))
        return false;
    Todo[n++] = ev;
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

// 1: a trigger that others switch works now.
static function byte Works(Triggers t)
{
    return byte(Trigger(t) == None || (Trigger(t).bInitiallyActive && t.bCollideActors) || t.Group == 'CoopHeld');
}

// Switched by the partner's word, not by an event: nobody sets it off now.
function Learn(Trigger t)
{
    local int i;

    for (i = 0; i < NumTrigs; i++)
        if (Kept.Trigs[i] == t)
            bTrigOn[i] = Works(t);
}

// The partner's figure entered or left one of our triggers: as if our own
// figure had (unless we stand in it ourselves).
function TriggerTick()
{
    local int i;
    local Triggers t;
    local bool bIn, bNew;
    local float r, h;

    r = Mgr.Player.CollisionRadius;
    h = Mgr.Player.CollisionHeight;
    for (i = 0; i < NumTrigs; i++)
    {
        t = Kept.Trigs[i];
        if (t == None || t.bDeleteMe)
            continue;
        bNew = bTrigOn[i] == 0;
        bTrigOn[i] = Works(t);
        bNew = bNew && bTrigOn[i] != 0;
        bIn = Inside(t, Mgr.RLoc, r, h);
        if (bIn == (bTrigIn[i] != 0))
        {
            // in and out again while our cutscene ran
            if (bVisit[i] != 0 && !Mgr.InCutscene() && !Mgr.CutsceneHeld())
            {
                bVisit[i] = 0;
                if (!bIn && t.bCollideActors && !Inside(t, Mgr.Player.Location, r, h))
                {
                    t.Touch(Mgr.Player);
                    t.UnTouch(Mgr.Player);
                }
            }
            // switched on with the partner in it: it goes off there at once
            else if (bNew && bIn && (Mgr.InCutscene() || Mgr.CutsceneHeld()))
                bTrigOn[i] = 0;   // (after our cutscene)
            else if (bNew && bIn && !Inside(t, Mgr.Player.Location, r, h))
            {
                Mgr.DebugLog("world sync: "$t.Name$" works again with "$Mgr.RemoteName$" in it");
                t.Touch(Mgr.Player);
            }
            continue;
        }
        if (Mgr.InCutscene() || Mgr.CutsceneHeld())
        {
            if (bIn)
                bVisit[i] = 1;   // (after our cutscene)
            continue;
        }
        // (a door's trigger may reach through that door: whether it counts for
        // who still stands in front of it, their own game says)
        if (bIn && bDoorTrig[i] != 0 && !Mgr.Player.FastTrace(t.Location, Mgr.RLoc))
            continue;
        bTrigIn[i] = byte(bIn);
        bVisit[i] = 0;
        if (!t.bCollideActors)
            continue;   // spent (once only, see CoopExtObstacles) or switched off
        if (Inside(t, Mgr.Player.Location, r, h))
            continue;
        if (bIn)
        {
            if (Mgr.MayPeerSay())
                Mgr.DebugLog("world sync: "$Mgr.RemoteName$" entered "$t.Name);
            t.Touch(Mgr.Player);
        }
        else
            t.UnTouch(Mgr.Player);
    }
}

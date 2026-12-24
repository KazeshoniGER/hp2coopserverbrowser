//================================================================================
// CoopExtSpawns - what appears by an event of the map appears in both games:
// the fire crabs of a trap, beans, fireworks, falling dust.
//
// The map's SpawnThingies answer to an event, and many events happen in one
// game only (a trap one player walks into). Each game tells the partner how
// often such an event has happened (SW); what has happened there more often
// than here happens here, too. The same event in both games (a cutscene both
// see) is one: everything appears once.
//
// A creature gets the same name in both games (IdOf), so CoopExtFoes can lead
// it. Items are shared by CoopExtGoodies: the host's count.
//
// Who comes later to a map gets the creatures it has not seen; the dead ones
// go again at once (CoopExtFoes tells them).
//
// From the partner only: an event of this map that makes something appear,
// and a number, at most AHEAD_... more than ours in all; from the guest only
// if it is near what sets it off.
//================================================================================

class CoopExtSpawns extends Object;

const MARK = "CoopF_";        // Group of a creature: MARK and its name in both games
const AHEAD_GOODS = 8;        // so much more often in all it may have happened there
const AHEAD_FX = 200;
const MOST = 100000;
const RATE = 20.0;            // messages a second we take from the partner
const BURST = 150.0;
const REACH = 4096.0;         // the guest makes appear only what is this near to them
const NEAR_IT = 300.0;        // a new creature is this near to what made it
const SHOW_RATE = 10.0;       // so often a second what only the partner had happens here
const SHOW_BURST = 20.0;
const MEET_TIME = 5.0;        // what is told as old so long after we met is
const FAR_EVERY = 0.5;        // so often we look whether the guest has come near
const HOLD_MAX = 60.0;        // a cutscene holds it no longer than this

var CoopManager Mgr;
var CoopKeep Kept;
var CoopExtWorld World;
var CoopExtFoes Foes;
var CoopExtCutscene Cut;
var LevelInfo ForLevel;
var int NumEars;
var bool bPartnerHere;
var float Tokens, TokensAt, ShowTokens;
var float FarAt;              // when to look again, and for which ear
var int FarNext;
var int FarOf;                // the guest (its connection) the ears' Far is from
var float MetAt;              // when the partner first was on this map with us, -1: not yet

function Init(CoopManager m, CoopExtWorld w, CoopExtFoes f, CoopExtCutscene c)
{
    Mgr = m;
    World = w;
    Foes = f;
    Cut = c;
    LevelReset();
}

function LevelReset()
{
    ForLevel = None;
    NumEars = 0;
    bPartnerHere = false;
    TokensAt = 0;
    Tokens = BURST;
    ShowTokens = SHOW_BURST;
    FarAt = 0;
    MetAt = -1;
}

function LinkReset()
{
    local int i;

    bPartnerHere = false;
    // (their next word tells whether their level goes on or started over)
    if (Mgr.Link == None || Mgr.Link.PeerEpoch == FarOf)
        return;
    FarOf = Mgr.Link.PeerEpoch;
    for (i = 0; i < NumEars; i++)
        if (Kept.SpawnEars[i] != None)
            Kept.SpawnEars[i].bNewLink = true;
}

function Build()
{
    local CoopSpawnEar e;
    local SpawnThingy t;
    local int i;

    if (ForLevel == Mgr.Level)
        return;
    LevelReset();
    ForLevel = Mgr.Level;
    // those of a loaded save
    foreach Mgr.AllActors(class'CoopSpawnEar', e)
        if (NumEars < ArrayCount(Kept.SpawnEars))
        {
            e.bOldTaken = false;
            e.Far = 0;
            e.FarOld = 0;
            e.Skip = 0;
            e.bNewLink = false;
            Kept.SpawnEars[NumEars++] = e;
        }
    foreach Mgr.AllActors(class'SpawnThingy', t)
    {
        if (t.Tag == '' || t.SpawnClass == None || t.bDeleteMe)
            continue;
        for (i = 0; i < NumEars; i++)
            if (Kept.SpawnEars[i].Tag == t.Tag && Kept.SpawnEars[i].NumOf < ArrayCount(e.Of))
                break;
        if (i == NumEars)
        {
            if (NumEars >= ArrayCount(Kept.SpawnEars))
                continue;
            e = Mgr.Spawn(class'CoopSpawnEar', , t.Tag);
            if (e == None)
                continue;
            Kept.SpawnEars[NumEars++] = e;
        }
        e = Kept.SpawnEars[i];
        e.Of[e.NumOf++] = t;
        e.bGoods = e.bGoods || ClassIsChildOf(t.SpawnClass, class'HPawn') || ClassIsChildOf(t.SpawnClass, class'HProp');
        t.Tag = '';
    }
}

function Tick(float dt)
{
    local int i;
    local bool here, scene, bLooked;
    local CoopSpawnEar e;

    if (Mgr.Player == None)
        return;
    Build();
    here = World.PartnerHere();
    if (here && !bPartnerHere)
        for (i = 0; i < NumEars; i++)
            if (Kept.SpawnEars[i] != None && Kept.SpawnEars[i].Ours > 0)
                Tell(Kept.SpawnEars[i], true);
    if (here && MetAt < 0)
        MetAt = Mgr.Level.TimeSeconds;
    bPartnerHere = here;
    if (here && Mgr.bIsHost && Mgr.Level.TimeSeconds > FarAt)
        FarTick();
    ShowTokens = FMin(SHOW_BURST, ShowTokens + dt * SHOW_RATE);
    for (i = 0; i < NumEars; i++)
    {
        e = Kept.SpawnEars[i];
        if (e == None)
            continue;
        if (e.Told != e.Ours && here)
            Tell(e, false);
        if (e.Theirs <= e.Shown)
        {
            e.HoldAt = 0;
            continue;
        }
        // our copy of the scene will do it at the right moment
        if (e.HoldAt == 0)
            e.HoldAt = Mgr.Level.TimeSeconds;
        if (!bLooked)
            scene = Cut.SceneOn();
        bLooked = true;
        if (scene && Mgr.Level.TimeSeconds - e.HoldAt < HOLD_MAX)
            continue;
        if (ShowTokens < 1)
            continue;
        ShowTokens -= 1;
        Mgr.DebugLog("spawns: "$e.Tag$" as in "$Mgr.RemoteName$"'s game");
        e.Show(Mgr.Player, Mgr.Player, false);
    }
}

function Tell(CoopSpawnEar e, bool bOld)
{
    e.Told = e.Ours;
    Mgr.SendPeer("SW|"$e.Tag$"|"$Min(e.Ours, MOST)$"|"$int(bOld));
}

// Sets off t for the no-th time. A creature that comes gets its name.
static function Fire(SpawnThingy t, int no, Actor Other, Pawn EventInstigator)
{
    local HChar c, was[64];
    local int n, i;

    if (!ClassIsChildOf(t.SpawnClass, class'HChar'))
    {
        t.Trigger(Other, EventInstigator);
        return;
    }
    foreach t.RadiusActors(class'HChar', c, NEAR_IT)
        if (c.Class == t.SpawnClass && n < ArrayCount(was))
            was[n++] = c;
    t.Trigger(Other, EventInstigator);
    foreach t.RadiusActors(class'HChar', c, NEAR_IT)
    {
        if (c.Class != t.SpawnClass || Left(string(c.Group), Len(MARK)) == MARK)
            continue;
        for (i = 0; i < n; i++)
            if (was[i] == c)
                break;
        if (i == n)
        {
            SetMark(c, MARK$t.Name$"_"$no);
            return;
        }
    }
}

// (name("...") finds only names the game has already: this makes a new one)
static function SetMark(Actor a, string s)
{
    if (Len(s) < 60)
        a.SetPropertyText("Group", s);
}

// The name of a creature in both games.
static function string IdOf(Actor a)
{
    if (Left(string(a.Group), Len(MARK)) == MARK)
        return Mid(string(a.Group), Len(MARK));
    return string(a.Name);
}

// A new creature that is in no list yet: one from a chest that throws out
// creatures (GenericSpawner) is numbered for that chest.
function NameNew(HChar c)
{
    local GenericSpawner s;
    local HChar o;
    local int k, no;
    local string id;

    if (Mgr.Level.TimeSeconds < 5 || Left(string(c.Group), Len(MARK)) == MARK)
        return;
    foreach Mgr.RadiusActors(class'GenericSpawner', s, NEAR_IT, c.Location)
    {
        for (k = 0; k < ArrayCount(s.GoodieToSpawn); k++)
            if (s.GoodieToSpawn[k] == c.Class)
                break;
        if (k == ArrayCount(s.GoodieToSpawn))
            continue;
        id = MARK$s.Name$"_";
        foreach Mgr.AllActors(class'HChar', o)
            if (Left(string(o.Group), Len(id)) ~= id)
                no = Max(no, int(Mid(string(o.Group), Len(id))));
        for (k = 0; k < Foes.NumFoes; k++)
            if (Left(MARK$Foes.FName[k], Len(id)) ~= id)
                no = Max(no, int(Mid(MARK$Foes.FName[k], Len(id))));
        SetMark(c, id$(no + 1));
        return;
    }
}

// SW from the partner. True if it was ours.
function bool PeerMessage(out string parts[24], int n)
{
    local CoopSpawnEar e;
    local int i, times, ahead;
    local bool bOld;

    if (parts[2] != "SW")
        return false;
    if (n < 6 || Mgr.Player == None)
        return true;
    Build();
    if (!World.Hears())
        return true;
    Tokens = FMin(BURST, Tokens + (Mgr.Level.TimeSeconds - TokensAt) * RATE);
    TokensAt = Mgr.Level.TimeSeconds;
    if (Tokens < 1)
        return true;
    Tokens -= 1;
    for (i = 0; i < NumEars; i++)
        if (Kept.SpawnEars[i] != None && string(Kept.SpawnEars[i].Tag) ~= parts[3])
            break;
    if (i == NumEars)
        return true;
    e = Kept.SpawnEars[i];
    if (e.bNewLink)
    {
        e.bNewLink = false;
        // (their level started over: they count from the beginning)
        if (parts[5] != "1" || int(parts[4]) < Max(e.Skip, Max(e.Far, e.FarOld)))
        {
            e.Far = 0;
            e.FarOld = 0;
            e.Skip = 0;
        }
    }
    // (after a gap in the connection all is told as old again: what happened
    // meanwhile is not)
    bOld = parts[5] == "1" && (MetAt < 0 || Mgr.Level.TimeSeconds - MetAt <= MEET_TIME);
    ahead = AHEAD_FX;
    if (e.bGoods)
        ahead = AHEAD_GOODS + e.Skip;
    // (these only go into Skip)
    if (bOld && Mgr.bIsHost && e.bGoods && !e.Creatures())
        ahead = MOST;
    // (from ours, not from what has happened here with the partner's: else
    // the limit would go up with each message)
    times = Clamp(int(parts[4]), 0, Min(MOST, e.Ours + ahead));
    if (times <= Max(e.Theirs, e.Shown))
        return true;
    if (!Mgr.bIsHost || NearIt(e))
    {
        TakeFar(e);
        Take(e, times, bOld);
    }
    // (they do not say it again: it counts when they come near)
    else if (bOld)
        e.FarOld = Max(e.FarOld, times);
    else
        e.Far = Max(e.Far, times);
    return true;
}

// Host: is the guest near now?
function FarTick()
{
    local CoopSpawnEar e;
    local int i;

    FarAt = Mgr.Level.TimeSeconds + FAR_EVERY;
    for (i = 0; i < NumEars; i++)
    {
        FarNext = (FarNext + 1) % NumEars;
        e = Kept.SpawnEars[FarNext];
        if (e != None && !e.bNewLink && (e.Far > 0 || e.FarOld > 0))
            break;
    }
    if (i < NumEars && NearIt(e))
        TakeFar(e);
}

function TakeFar(CoopSpawnEar e)
{
    if (e.FarOld > 0)
        Take(e, e.FarOld, true);
    if (e.Far > 0)
        Take(e, e.Far, false);
    e.FarOld = 0;
    e.Far = 0;
}

// The partner's count of e is true.
function Take(CoopSpawnEar e, int times, bool bOld)
{
    if (!bOld)
    {
        e.Theirs = Max(e.Theirs, times - e.Skip);
        return;
    }
    if (times <= Max(e.Theirs, e.Shown))
        return;
    // it happened before we met: only the creatures are still there. Items
    // the guest says were there take none away from the host's
    if (Mgr.bIsHost && e.bGoods && !e.Creatures())
        e.Skip = Max(e.Skip, times - Max(e.Theirs, e.Shown));
    if (e.bOldTaken || e.Skip > 0)
        return;
    e.bOldTaken = true;
    e.Theirs = times;
    while (e.Shown < times && e.bGoods)
        e.Show(Mgr.Player, Mgr.Player, true);
    e.Shown = Max(e.Shown, times);
    // (sparks and dust: from here on each time counts)
    if (!e.bGoods)
    {
        e.Ours = e.Shown;
        e.Theirs = e.Shown;
        e.Told = e.Ours;
    }
    else
        Foes.AddNew();
}

// The guest is where it appears, or near something that sets it off.
function bool NearIt(CoopSpawnEar e)
{
    local int i;

    for (i = 0; i < e.NumOf; i++)
        if (e.Of[i] != None && World.GuestNear(e.Of[i].Location, REACH))
            return true;
    return World.PeerCanSetOff(e.Tag);
}

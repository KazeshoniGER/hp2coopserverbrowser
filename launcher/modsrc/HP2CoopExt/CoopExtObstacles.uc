//================================================================================
// CoopExtObstacles - what a spell clears away is the same for both: plants to
// cut, slime, gargoyles, padlocks, spell signs that work once, what Lumos
// shows, chests and other things that throw out items. So is a secret area
// one of them has found, and a trigger on the way that works once (the part
// of it that is for one player waits until the other one comes there too).
//
// The partner's spells fly here too and mostly do this by themselves. But
// one can miss here, something else can clear the way (the rolling boulder
// tears the vines), or the partner joins later. So each game watches these
// things. A change of ours gets a number one higher than the last change
// and goes to the partner (OB). The higher number wins, at the same number
// the host's. The partner waits GRACE for its own spell, then does it as
// the game would. A partner who comes onto our map gets the host's state.
//
// The boulder that chases the players rolls in both games, whoever sets it
// off. The host tells where its boulder is (OR), the guest's rolls a bit
// faster or slower until it is there too.
//
// Triggers that others switch on or off for good (OA): the host's tells once
// which of them work, for a partner who starts the map anew.
//
// From the partner only: names of such things on this map, 0 or 1, a place.
// Nothing is spawned but the game's own cleaning effect.
//================================================================================

class CoopExtObstacles extends Object;

const MAX_OBST = 256;
const SCAN_EVERY = 0.1;
const SEND_BATCH = 10;
const GRACE = 1.5;            // time for the spell shown here to do it
const REACH = 4096.0;         // the guest clears only what is this near to them
const ROLL_EVERY = 0.25;
const REST_EVERY = 3.0;       // the boulder at its end is told this much later
const ROLL_OFF = 400.0;       // farther apart: brought there
const ROLL_PATH = 500.0;      // ... only beside its own path,
const ROLL_CLEAR = 600.0;     // ... and never this near our player: it kills
const REARM = 10.0;
const RATE = 100.0;           // messages a second we take from the partner
const BURST = 300.0;
const ASK_RATE = 2.0;         // plants and padlocks long gone: answers a second
const TURNS_EVERY = 0.5;
const TURNS_REST = 2.0;       // unchanged for so long
const SWITCH_AFTER = 4.0;     // the partner is here: the switched triggers are told then
const SEEN = 2000.0;          // the guest sees a chest open from this near

var CoopManager Mgr;
var CoopKeep Kept;
var CoopExtWorld World;
var LevelInfo ForLevel;

var string OName[256];
var byte bCleared[256];
var int Gen[256];             // number of the newest change we know of
var int SentGen[256];
var byte bWant[256];          // the partner's state, not ours yet
var byte bMine[256];          // set off by the partner; our own part of it is still to come
var byte bSetOff[256];        // slime: what follows from the partner's spell has happened
var byte bClaim[256];         // host: gone in the guest's world, but they were not near
var float WantAt[256];        // ... 0: nothing to do
var int NumObst;
var float ScanAt, RollAt, RearmAt;
var int RollCount;            // the boulder: how often set off, as last seen
var int AskNext;              // guest: AskTick
var bool bPartnerHere, bMet;
var string SwitchWas;          // guest: SwitchList when we met
var bool bSwitched;           // guest: heard which triggers work
var float SwitchAt;           // host: tell it then (0: done)
var byte TurnWas[8];          // CoopKeep.TurnTrig: how it and its door were (0: not looked yet)
var float TurnAt[8];          // ... since when
var float TurnsLook;
var float Tokens, TokensAt, AskTokens;

function Init(CoopManager m, CoopExtWorld w)
{
    Mgr = m;
    World = w;
    LevelReset();
}

function LevelReset()
{
    if (RearmAt > 0 && ForLevel == Mgr.Level)
        ArmRoller(true);
    RearmAt = 0;
    RollCount = 0;
    ForLevel = None;
    NumObst = 0;
    bPartnerHere = false;
    bMet = false;
    bSwitched = false;
    SwitchAt = 0;
    ScanAt = 0;
    RollAt = 0;
    TokensAt = 0;
    Tokens = BURST;
    AskTokens = MAX_OBST;
    SwitchWas = "";
    TurnsLook = 0;
    for (NumObst = 0; NumObst < ArrayCount(TurnWas); NumObst++)
        TurnWas[NumObst] = 0;
    NumObst = 0;
}

function LinkReset()
{
    local int i;

    for (i = 0; i < NumObst; i++)
        SentGen[i] = 0;
    if (Mgr.bIsHost && bPartnerHere)
        SwitchAt = Mgr.Level.TimeSeconds + SWITCH_AFTER;
    bSwitched = false;
    SwitchWas = SwitchList();
    AskNext = 0;
}

function bool IsObstacle(Actor a)
{
    // (one that only starts a cutscene or is for one player stays: the other
    // may still have to walk into it. One used up long ago counts too: a
    // partner who starts this map anew has it still.)
    if (a.Class.Name == 'Trigger')
        return Trigger(a).bTriggerOnceOnly && a.Event != '' && (World.SafeEvent(a.Event) || World.MixedEvent(a.Event));
    if (a.IsA('spellTrigger'))
        return Trigger(a).bTriggerOnceOnly;
    return a.IsA('HAlohomora') || a.IsA('LumosTrigger') || chestbronze(a) != None || bronzecauldron(a) != None || GenericSpawner(a) != None
        || a.IsA('HDiffindo') || a.IsA('Ectoplasma') || a.IsA('gargoyle')
        || a.IsA('SecretAreaMarker') || a.IsA('AragogWebAnchor');
}

function Build()
{
    local Actor a;

    if (ForLevel == Mgr.Level)
        return;
    LevelReset();
    ForLevel = Mgr.Level;
    Kept.Roller = None;
    FindTurns();
    foreach Mgr.AllActors(class'Actor', a)
    {
        if (BoulderChase(a) != None)
        {
            Kept.Roller = BoulderChase(a);
            RollCount = Kept.Roller.TriggerCount;
        }
        if (NumObst >= MAX_OBST || a.bDeleteMe || !IsObstacle(a))
            continue;
        Kept.Obst[NumObst] = a;
        OName[NumObst] = string(a.Name);
        bCleared[NumObst] = StateOf(a);
        Gen[NumObst] = 0;
        SentGen[NumObst] = 0;
        WantAt[NumObst] = 0;
        bSetOff[NumObst] = 0;
        bMine[NumObst] = 0;
        bClaim[NumObst] = 0;
        NumObst++;
    }
    ArmRoller(true);        // (a save made while it was off)
}

// 1: cleared away, lit, used up or found.
static function byte StateOf(Actor a)
{
    if (a == None || a.bDeleteMe)
        return 1;
    if (a.IsA('Trigger'))
        return byte(!a.bCollideActors && a.Group != 'CoopHeld');   // (that: asleep, see CoopExtGates)
    if (LumosTrigger(a) != None)
        return byte(LumosTrigger(a).bFirstEventSent);
    if (chestbronze(a) != None)
        return byte(chestbronze(a).bOpened);
    if (bronzecauldron(a) != None)
        return byte(bronzecauldron(a).bOpened);
    if (GenericSpawner(a) != None)
        return byte(GenericSpawner(a).Lives <= 0);
    if (a.IsA('HAlohomora'))
        return 0;
    if (a.IsA('Ectoplasma'))
        return byte(a.IsInState('stateHiding') || a.bHidden);
    if (a.IsA('SecretAreaMarker'))
        return byte(SecretAreaMarker(a).bFound);
    if (a.IsA('gargoyle'))
        return byte(a.IsInState('Green'));
    if (a.IsA('AragogWebAnchor'))
        return byte(a.IsInState('HitBySpell'));
    return byte(a.IsInState('stateHitByDiffindo') || a.IsInState('stateHitByDiffindoNoFX'));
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
    here = World.PartnerHere();
    if (here && !bPartnerHere)
        Meet();
    bPartnerHere = here;
    if (SwitchAt > 0 && here && Mgr.Level.TimeSeconds > SwitchAt && Mgr.LinkHasRoom())
        TellSwitched();
    TurnsTick(Mgr.Level.TimeSeconds);
    if (here && !Mgr.bIsHost)
        AskTick();
    Scan(here);
    TellRoller(here);
}

// Host: Aragog would fall in the middle of the scene that brings him in.
function bool TooSoon(AragogWebAnchor w)
{
    return w != None && Mgr.bIsHost && w.Spider != None
        && (CoopExtMain(Mgr.Ext).Foes.InBigScene() || w.Spider.IsInState('AragogBegin') || w.Spider.IsInState('CutIdle'));
}

// The partner has come to this map: the host's world counts.
function Meet()
{
    local int i;

    for (i = 0; i < NumObst; i++)
    {
        if (Mgr.bIsHost)
            Gen[i] = Max(1, Gen[i]);
        else if (!bMet)
            Gen[i] = 0;
        SentGen[i] = 0;
    }
    if (!Mgr.bIsHost && !bMet)
        AskNext = 0;
    bMet = true;
    SwitchWas = SwitchList();
    if (Mgr.bIsHost)
        SwitchAt = Mgr.Level.TimeSeconds + SWITCH_AFTER;
}

// Guest: a plant or a jar that is here may be gone in the host's world since
// before the host read this map: only the host can say so.
function AskTick()
{
    local int i;

    while (AskNext < NumObst && Mgr.LinkHasRoom())
    {
        i = AskNext;
        AskNext++;
        if (Gen[i] == 0 && (HDiffindo(Kept.Obst[i]) != None || HAlohomora(Kept.Obst[i]) != None || AragogWebAnchor(Kept.Obst[i]) != None
            || (GenericSpawner(Kept.Obst[i]) != None && GenericSpawner(Kept.Obst[i]).bDestroable)))
            Mgr.SendPeer("OB|"$OName[i]$"|0|0");
    }
}

// Switched by others, on or off for good, and not only for one player: not
// those that are off just while their own scene plays (moving stairs).
function bool Switched(Trigger t)
{
    if (t.IsA('PopupTrigger') || t.IsA('NewMusicTrigger'))
        return false;
    if (t.InitialState == 'OtherTriggerToggles')
        return World.SafeEvent(t.Event);
    if (t.InitialState == 'OtherTriggerDetermines')
        return !World.ShowsAgain(t.Event);
    return t.InitialState == 'OtherTriggerTurnsOn' || t.InitialState == 'OtherTriggerTurnsOff';
}

// Host: which of them work here.
function TellSwitched()
{
    local string s;

    SwitchAt = 0;
    s = SwitchList();
    if (s != "")
        Mgr.SendPeer("OA|"$s$",");
}

function string SwitchList()
{
    local Trigger t;
    local string s;

    foreach Mgr.AllActors(class'Trigger', t)
    {
        if (!Switched(t))
            continue;
        if (Len(s) + Len(string(t.Name)) > 800)
        {
            Mgr.LogMsg("obstacles: too many switched triggers to tell of all");
            break;
        }
        s = s$","$t.Name$":"$int(t.bInitiallyActive);
    }
    return s;
}

// A door whose two triggers switch each other in turn: with a player at each,
// both games may have set them off in a different order. The door itself is the
// same in both, so at rest it says which of them works.
function TurnsTick(float now)
{
    local int i, k;
    local Trigger t;
    local bool on;

    if (now < TurnsLook)
        return;
    TurnsLook = now + TURNS_EVERY;
    for (i = 0; i < ArrayCount(Kept.TurnTrig); i++)
    {
        t = Kept.TurnTrig[i];
        if (t == None || Kept.TurnDoor[i] == None)
            continue;
        k = 1 + int(Kept.TurnDoor[i].KeyNum != 0) + 2 * int(t.bInitiallyActive);
        if (k != TurnWas[i] || Kept.TurnDoor[i].bInterpolating || Mgr.InCutscene())
        {
            TurnWas[i] = k;
            TurnAt[i] = now;
            continue;
        }
        on = (Kept.TurnDoor[i].KeyNum != 0) == (Kept.TurnOpen[i] != 0);
        if (on == t.bInitiallyActive || now - TurnAt[i] < TURNS_REST)
            continue;
        t.bInitiallyActive = on;
        World.Learn(t);
        Mgr.LogMsg("trigger "$t.Name$" goes by its door again: "$on);
    }
}

// Finds them, once: a save remembers them.
function FindTurns()
{
    local Trigger t;
    local Mover m;
    local int n;

    if (Kept.bTurns)
        return;
    Kept.bTurns = true;
    foreach Mgr.AllActors(class'Trigger', t)
    {
        if (n >= ArrayCount(Kept.TurnTrig))
            return;
        if (t.InitialState != 'OtherTriggerToggles' || t.bTriggerOnceOnly || t.Event == '')
            continue;
        m = TurnsDoor(t);
        if (m == None)
            continue;
        Kept.TurnTrig[n] = t;
        Kept.TurnDoor[n] = m;
        Kept.TurnOpen[n] = byte(t.bInitiallyActive == (m.KeyNum != 0));
        n++;
    }
}

// The door it moves through a dispatcher that switches the trigger itself too.
function Mover TurnsDoor(Trigger t)
{
    local Dispatcher d;
    local Mover m, found;
    local int i;
    local bool bSelf;

    foreach Mgr.AllActors(class'Dispatcher', d, t.Event)
        for (i = 0; i < ArrayCount(d.OutEvents); i++)
        {
            if (d.OutEvents[i] == '')
                continue;
            if (d.OutEvents[i] == t.Tag)
                bSelf = true;
            foreach Mgr.AllActors(class'Mover', m, d.OutEvents[i])
                if (m.InitialState == 'TriggerToggle' && m.NumKeys == 2)
                    found = m;
        }
    if (bSelf)
        return found;
    return None;
}

// Guest: ours are the same. (Set, not set off: what followed from the switch
// has its own sync.)
function PeerSwitched(string s)
{
    local Trigger t;
    local bool on;

    if (Mgr.bIsHost || bSwitched || Len(s) > 1000)
        return;
    bSwitched = true;
    foreach Mgr.AllActors(class'Trigger', t)
    {
        if (!Switched(t))
            continue;
        on = InStr(s, ","$t.Name$":1,") >= 0;
        // (switched here since we met: the host's game hears of that)
        if (InStr(SwitchWas$",", ","$t.Name$":"$int(!t.bInitiallyActive)$",") >= 0)
            continue;
        if (on == t.bInitiallyActive || (!on && InStr(s, ","$t.Name$":0,") < 0))
            continue;
        Mgr.LogMsg("trigger "$t.Name$" works as in "$Mgr.RemoteName$"'s game: "$on);
        t.bInitiallyActive = on;
        World.Learn(t);
        if (t.IsA('spellTrigger'))
            t.bProjTarget = on;
    }
}

function Scan(bool here)
{
    local int i, sent;
    local byte now;

    for (i = 0; i < NumObst; i++)
    {
        // (looked at again when the guest comes there)
        if (bClaim[i] != 0 && here && Mgr.bIsHost
            && (Kept.Obst[i] == None || World.GuestNear(Kept.Obst[i].Location, REACH)))
        {
            bClaim[i] = 0;
            if (StateOf(Kept.Obst[i]) == 0)
                Change(Kept.Obst[i], true, i);
        }
        now = StateOf(Kept.Obst[i]);
        if (now != bCleared[i])
        {
            bCleared[i] = now;
            Regrown(i);
            if (WantAt[i] == 0 || bWant[i] != now)
                Gen[i]++;
        }
        if (bMine[i] != 0 && !Mgr.InCutscene() && !Mgr.CutsceneHeld() && Kept.Obst[i] != None
            && World.Inside(Kept.Obst[i], Mgr.Player.Location, Mgr.Player.CollisionRadius, Mgr.Player.CollisionHeight))
        {
            bMine[i] = 0;
            World.OwnPart(Kept.Obst[i].Event);
        }
        if (WantAt[i] != 0)
        {
            if (now == bWant[i])
                WantAt[i] = 0;
            // (one of Aragog's webs: not before the fight)
            else if (Mgr.Level.TimeSeconds > WantAt[i] && !TooSoon(AragogWebAnchor(Kept.Obst[i])))
            {
                WantAt[i] = 0;
                Change(Kept.Obst[i], bWant[i] != 0, i);
                bCleared[i] = StateOf(Kept.Obst[i]);
                Regrown(i);
            }
        }
        if (here && Gen[i] != SentGen[i] && sent < SEND_BATCH && Mgr.LinkHasRoom())
        {
            SentGen[i] = Gen[i];
            Mgr.SendPeer("OB|"$OName[i]$"|"$bCleared[i]$"|"$Gen[i]);
            sent++;
        }
    }
}

// Slime that is there again: what follows when it goes follows once more.
function Regrown(int i)
{
    if (bCleared[i] == 0 && ComesBack(Kept.Obst[i]))
        bSetOff[i] = 0;
}

// As the game does it when a spell hits, but what starts a cutscene or
// belongs to one player is not set off here: those have their own sync.
function Change(Actor a, bool bClear, int i)
{
    local Ectoplasma e;
    local name ev;

    if (a == None || a.bDeleteMe)
        return;
    Mgr.DebugLog("obstacle "$a.Name$" as in the partner's game: "$bClear);
    e = Ectoplasma(a);
    if (e != None && !bClear)
    {
        e.bHidden = false;
        e.DrawScale = e.GetDefaultDrawScale();
        e.GotoState('stateShowing');
        return;
    }
    if (!bClear)
    {
        // the host did not take it as set off: it works here again, too, or
        // it would be used up for us and not for them
        if (!Mgr.bIsHost && Trigger(a) != None && World.SafeEvent(a.Event)
            && (a.Class.Name == 'Trigger' || a.IsA('spellTrigger')))
        {
            a.SetCollision(true);
            a.bProjTarget = a.default.bProjTarget;
            World.Learn(Trigger(a));
        }
        return;
    }
    if (e != None)
    {
        if (bSetOff[i] == 0)
            World.MakeUp(e.Event, true);
        bSetOff[i] = 1;
        e.fxHit = e.Spawn(e.fxHitClass, e, , e.Location);
        e.fxReact = e.Spawn(e.fxReactClass, e, , e.Location);
        if (e.fxHit == None || e.fxReact == None)
            e.bHidden = true;       // (its shrinking needs both)
        e.GotoState('stateHiding');
    }
    else if (a.IsA('SecretAreaMarker'))
        SecretAreaMarker(a).OnFound();
    else if (a.IsA('gargoyle'))
        a.GotoState('Green');
    else if (AragogWebAnchor(a) != None)
        AragogWebAnchor(a).HandleSpellDiffindo();   // (he hangs on one less)
    else if (a.Class.Name == 'Trigger')
    {
        a.SetCollision(false);
        bMine[i] = byte(!World.SafeEvent(a.Event));
        World.MakeUp(a.Event, true);
    }
    else if (LumosTrigger(a) != None)
    {
        LumosTrigger(a).bFirstEventSent = true;
        World.MakeUp(a.Event, true);
    }
    else if (HAlohomora(a) != None)
    {
        ev = a.Event;
        a.Destroy();
        World.MakeUp(ev, true);
    }
    else if (chestbronze(a) != None || bronzecauldron(a) != None || GenericSpawner(a) != None)
        OpenUp(a);
    else if (a.IsA('spellTrigger'))
    {
        a.SetCollision(false);
        a.bProjTarget = false;
        World.MakeUp(a.Event, true);
    }
    else
    {
        ev = a.Event;
        a.Event = '';
        a.GotoState('stateHitByDiffindo');
        World.MakeUp(ev, true);
    }
}

// A chest, a cauldron or a box the partner has opened. The host's throws out
// its items (they are the ones both see, CoopExtGoodies).
function OpenUp(Actor a)
{
    local GenericSpawner s;

    s = GenericSpawner(a);
    if (Mgr.bIsHost || VSize(a.Location - Mgr.Player.Location) < SEEN)
    {
        if (s != None)
        {
            s.Lives = 1;
            s.GotoState('stateHitBySpell');
        }
        else
            a.GotoState('turnover');
        return;
    }
    if (s != None)
    {
        s.Lives = 0;
        Kept.NoSpell(s);
        s.GotoState('stateEnd');
        return;
    }
    if (chestbronze(a) != None)
        chestbronze(a).bOpened = true;
    else
        bronzecauldron(a).bOpened = true;
    a.GotoState('stillOpen');
}

// Things of that name are taken off the map when they are used up (AskTick).
static function bool Vanishes(string s)
{
    return Left(s, 8) ~= "Diffindo" || Left(s, 7) ~= "Padlock" || Left(s, 9) ~= "BarkSpawn" || Left(s, 10) ~= "MucusSpawn"
        || Left(s, 15) ~= "AragogWebAnchor";
}

// What is cleared away may be there again.
static function bool ComesBack(Actor a)
{
    return Ectoplasma(a) != None && (Ectoplasma(a).bEctoRegrows || Ectoplasma(a).bGrowOnEvent);
}

function int Find(string s)
{
    local int i;

    for (i = 0; i < NumObst; i++)
        if (OName[i] == s)
            return i;
    return -1;
}

// OA, OB, OR from the partner. True if it was one of ours.
function bool PeerMessage(out string parts[24], int n)
{
    local int i, g;

    if (parts[2] != "OB" && parts[2] != "OR" && parts[2] != "OA")
        return false;
    if (n < 4 || (n < 5 && parts[2] != "OA") || Mgr.Player == None)
        return true;
    Build();
    if (!World.PartnerHere(true))
        return true;
    // (as in CoopExtWorld)
    if (!Mgr.bIsHost && !bMet)
        Meet();
    AskTokens = FMin(MAX_OBST, AskTokens + (Mgr.Level.TimeSeconds - TokensAt) * ASK_RATE);
    Tokens = FMin(BURST, Tokens + (Mgr.Level.TimeSeconds - TokensAt) * RATE);
    TokensAt = Mgr.Level.TimeSeconds;
    if (Tokens < 1)
        return true;
    Tokens -= 1;
    if (parts[2] == "OA")
    {
        PeerSwitched(parts[3]);
        return true;
    }
    if (parts[2] == "OR")
    {
        PeerRoller(parts, n);
        return true;
    }
    if (n < 6 || Len(parts[3]) > 40)
        return true;
    i = Find(parts[3]);
    g = int(parts[5]);
    if (i < 0)
    {
        if (AskTokens < 1 || !Vanishes(parts[3]))
            return true;
        // the guest asks for a plant or a jar that is long gone here
        if (Mgr.bIsHost && g == 0)
        {
            AskTokens -= 1;
            Mgr.SendPeer("OB|"$parts[3]$"|1|1");
        }
        // the host's first word on this map is that it is still there: it went
        // here just before our save, which is a little younger than the host's
        // (said once; the host looks whether we are near, as always)
        else if (!Mgr.bIsHost && g == 1 && parts[4] == "0")
        {
            AskTokens -= 1;
            Mgr.SendPeer("OB|"$parts[3]$"|1|2");
        }
        return true;
    }
    if (g <= 0 || g > Gen[i] + 100000 || g < Gen[i] || (g == Gen[i] && Mgr.bIsHost))
        return true;
    if (Mgr.bIsHost && Kept.Obst[i] != None && (!World.GuestNear(Kept.Obst[i].Location, REACH)
        || (parts[4] != "1" && !ComesBack(Kept.Obst[i]))))
    {
        if (World.bDoubted)
            return true;
        // not from there, or gone for good: ours counts
        Gen[i] = g + 1;
        // (one that is off their map cannot come back there)
        bClaim[i] = byte(parts[4] == "1" && Vanishes(parts[3]));
        return true;
    }
    Gen[i] = g;
    SentGen[i] = g;
    bWant[i] = byte(parts[4] == "1");
    WantAt[i] = 0;
    if (bWant[i] != StateOf(Kept.Obst[i]))
        WantAt[i] = Mgr.Level.TimeSeconds + GRACE;
    return true;
}

// Host: a word of the guest's we do not believe after all: they hear that ours
// counts.
function Refuse(string word)
{
    local string f[24];
    local int i, g;

    if (class'CoopManager'.static.StrSplit("||"$word$"|", "|", f) < 6 || f[2] != "OB")
        return;
    i = Find(f[3]);
    g = int(f[5]);
    if (i >= 0 && g > Gen[i] && g <= Gen[i] + 100000)
        Gen[i] = g + 1;
}

// ---------------------------------------------------------------------------
// The boulder
// ---------------------------------------------------------------------------

// OR|how often it was set off (rolls, rolls faster)|place|point of its path|1: at its end
function TellRoller(bool bHere)
{
    local BoulderChase b;
    local bool bNow, bRests;
    local string p;

    b = Kept.Roller;
    if (b == None || b.bDeleteMe)
        return;
    if (RearmAt > 0 && Mgr.Level.TimeSeconds > RearmAt)
    {
        RearmAt = 0;
        ArmRoller(true);
    }
    if (!bHere)
        return;
    // (set off in our game: the partner's rolls at once)
    bNow = b.TriggerCount != RollCount;
    if (!bNow && (!Mgr.bIsHost || b.TriggerCount == 0 || Mgr.Level.TimeSeconds < RollAt || !Mgr.LinkHasRoom()))
        return;
    RollCount = b.TriggerCount;
    bRests = !b.IsInState('patrol');
    RollAt = Mgr.Level.TimeSeconds + ROLL_EVERY;
    if (bRests)
        RollAt += REST_EVERY;
    if (b.navP != None)
        p = string(b.navP.Name);
    Mgr.SendPeer("OR|"$b.TriggerCount$"|"$World.VecText(b.Location)$"|"$p$"|"$int(bRests));
}

// What sets it off, on or off: both run past it one after the other, and
// that is once (the second time makes it faster).
function ArmRoller(bool bOn)
{
    local Trigger t;

    if (Kept.Roller == None || Kept.Roller.Tag == '')
        return;
    foreach Mgr.AllActors(class'Trigger', t)
        if (t.Event == Kept.Roller.Tag && !t.bTriggerOnceOnly)
        {
            t.SetCollision(bOn);
            World.Learn(t);
        }
}

// v is on the way to p.
function bool BesidePath(PatrolPoint p, vector v)
{
    local PatrolPoint q;
    local vector D;

    if (VSize(v - p.Location) < ROLL_PATH)
        return true;
    foreach Mgr.AllActors(class'PatrolPoint', q)
        if (q.NextPatrol_ObjectName == p.Name)
        {
            D = p.Location - q.Location;
            D = q.Location + D * FClamp(((v - q.Location) dot D) / FMax(1, D dot D), 0, 1);
            if (VSize(v - D) < ROLL_PATH)
                return true;
        }
    return false;
}

function PeerRoller(out string parts[24], int n)
{
    local BoulderChase b;
    local PatrolPoint p;
    local vector v;
    local int c;

    b = Kept.Roller;
    if (n < 7 || b == None || b.bDeleteMe)
        return;
    c = Clamp(int(parts[3]), 0, 2);
    // (the guest: only near what sets it off)
    if (c > b.TriggerCount && (!Mgr.bIsHost || World.PeerCanSetOff(b.Tag)))
    {
        ArmRoller(false);
        RearmAt = Mgr.Level.TimeSeconds + REARM;
        while (b.TriggerCount < c)
            b.Trigger(Mgr.Player, Mgr.Player);
        RollCount = b.TriggerCount;
        Mgr.LogMsg("the boulder rolls as in "$Mgr.RemoteName$"'s game: "$RollCount);
    }
    // (one that has come to its end stays there)
    if (Mgr.bIsHost || b.TriggerCount == 0 || !World.ParseVec(parts[4], v) || !b.IsInState('patrol'))
        return;
    if (VSize(v - b.Location) > ROLL_OFF)
    {
        // (we came later, or ours was held up)
        foreach Mgr.AllActors(class'PatrolPoint', p)
            if (string(p.Name) == parts[5])
                break;
        if (p == None || VSize(v - Mgr.Player.Location) < ROLL_CLEAR || !BesidePath(p, v) || !b.SetLocation(v))
            return;
        b.navP = p;
    }
    if (parts[6] == "1")
    {
        // (at its end: ours stops there by itself, unless it was only now brought there)
        if (p != None && p.NextPatrol_ObjectName == 'None')
            b.PawnAtPatrolPoint(p);
        return;
    }
    // still slow here, fast there: soon the same
    if (c == b.TriggerCount)
        b.GroundSpeed = b.GroundRunSpeed * FClamp(1.0 + ((v - b.Location) dot Normal(b.Velocity)) / 300.0, 0.6, 1.3);
}

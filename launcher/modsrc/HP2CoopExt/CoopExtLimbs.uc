//================================================================================
// CoopExtLimbs - plants made of several figures.
//
// The arms of the Venomous Tentacula: each is a figure of its
// own, made when the map starts, with chance in what it does: whoever runs the
// plant (CoopExtFoes) says what they do, the other game shows it. An arm that
// has been cut off in one game is off in both (it never grows again).
//
//   ET|<plant>|<what each arm does, a digit each>
//
// The spiky plant: after a shot another figure without spikes stands in its
// place until they have grown back, and when it dies one that withers.
//   ET|<plant>|<1: bare>
//================================================================================

class CoopExtLimbs extends Object;

const REST = 0;
const STRIKE = 1;
const STUN = 2;
const STUNNED = 3;
const WAKES = 4;
const CUT = 5;
const AGAIN = 10.0;        // the same once more, in case it got lost
const FIRST_AGAIN = 2.0;   // ... the first (the partner may not be ready yet)
const CUT_BURST = 4.0;     // host: so many arms of ours the guest cuts at once ...
const CUT_RATE = 1.0;      // ... and so many more a second
const EARLY_CUTS = 36;     // ... and so many before we came to the map (all plants of the largest)

var CoopManager Mgr;
var string Sent[128];      // by CoopExtFoes' numbers
var float SentAt[128];
var string Theirs[128];
var string Shown[128];
var float CutTokens, CutAt;
var int EarlyCuts;

function LevelReset()
{
    local int i;

    for (i = 0; i < ArrayCount(Sent); i++)
        Forget(i);
    CutTokens = CUT_BURST;
    EarlyCuts = EARLY_CUTS;
    CutAt = 0;
}

function Forget(int i)
{
    Sent[i] = "";
    SentAt[i] = 0;
    Theirs[i] = "";
    Shown[i] = "";
}

// The partner is here (again): it hears everything anew.
function Meet(int i)
{
    Sent[i] = "";
}

function Heard(int i, string s)
{
    Theirs[i] = Left(s, 4);
}

// Host: what the guest says of a plant. bOurs: we run it, only the arms they
// have cut count. Cut off are only so many as one can cut near to it, and
// once what they had cut before we came (bEarly). What is left out they say
// again.
function HeardGuest(int i, Tentacula t, string s, bool bOurs, bool bEarly, bool bNear)
{
    local int k, d;
    local string r;

    CutTokens = FMin(CUT_BURST, CutTokens + (Mgr.Level.TimeSeconds - CutAt) * CUT_RATE);
    CutAt = Mgr.Level.TimeSeconds;
    for (k = 0; k < ArrayCount(t.limbs); k++)
    {
        d = At(s, k);
        if (At(Theirs[i], k) == CUT)
            d = CUT;
        else if (d == CUT && t.limbs[k] != None && t.limbs[k].bGood)
        {
            if (bEarly && EarlyCuts > 0)
                EarlyCuts--;
            else if (bNear && CutTokens >= 1)
                CutTokens -= 1;
            else
                d = REST;
        }
        else if (bOurs)
            d = REST;
        r = r$d;
    }
    Theirs[i] = r;
}

// When we have said it: it is said again after AGAIN.
function Said(int i, string s)
{
    SentAt[i] = Mgr.Level.TimeSeconds;
    if (Sent[i] == "")
        SentAt[i] += FIRST_AGAIN - AGAIN;
    Sent[i] = s;
}

static function int Doing(TentaculaLimb a)
{
    if (!a.bGood)
        return CUT;
    switch (a.GetStateName())
    {
        case 'stateStun':
            return STUN;
        case 'stateStunned':
            return STUNNED;
        case 'stateWake':
            return WAKES;
        case 'statePatrol':
            if (a.AnimSequence == 'Attack')
                return STRIKE;
    }
    return REST;
}

static function int At(string s, int k)
{
    return Clamp(int(Mid(s, k, 1)), REST, CUT);
}

// One plant. bOurs: our game runs it.
function Run(int i, string plant, Tentacula t, bool bOurs, bool bPartner)
{
    local int k, does;
    local bool bHit;
    local string s, now;
    local TentaculaLimb a;

    // (what comes and goes does not do so in a pause)
    if (Mgr.Level.Pauser != "")
        return;
    // (a copy picks no arm to strike our player with)
    if (!bOurs)
    {
        t.AttackLimb = None;
        t.AmbientSound = t.sndIdle;
    }
    for (k = 0; k < ArrayCount(t.limbs); k++)
    {
        a = t.limbs[k];
        if (a == None || a.bDeleteMe)
        {
            s = s$"0";
            if (!bOurs)
                now = now$"0";
            continue;
        }
        does = At(Theirs[i], k);
        if (does == CUT)
            CutOff(a);
        if (a.bGood && bOurs)
            Release(t, a, At(Shown[i], k));
        else if (a.bGood && does != At(Shown[i], k))
        {
            // (it comes round when the partner's does)
            a.MinStunnedTime = t.LimbTimeStunned.Max + 10;
            a.MaxStunnedTime = a.MinStunnedTime;
            // (hit in our game, too: it lies there already and was heard)
            if (does != STUN || (!a.IsInState('stateStun') && !a.IsInState('stateStunned')))
            {
                Show(a, does, At(Shown[i], k));
                // (not the first look at it)
                if (does == STUN && Shown[i] != "")
                    bHit = true;
            }
        }
        s = s$Doing(a);
        if (!bOurs)
            now = now$does;
    }
    Shown[i] = now;
    // (they are stunned when the body is hit)
    if (bHit)
        t.PlaySoundOuch();
    if (bOurs)
        Theirs[i] = CutsOf(Theirs[i]);
    // (what we only show says nothing new, except for an arm cut off here)
    if (!bPartner || !Mgr.LinkHasRoom())
        return;
    if (!bOurs)
        s = CutsOf(s);
    if (s == Sent[i] && Mgr.Level.TimeSeconds - SentAt[i] < AGAIN)
        return;
    Said(i, s);
    Mgr.SendPeer("ET|"$plant$"|"$s);
}

// One spiky plant. bOurs: our game runs it. bStill: its own logic is off.
function RunSpiky(int i, string plant, SpikyPlant p, bool bOurs, bool bStill, bool bPartner)
{
    local string s;
    local bool bBare;

    if (Mgr.Level.Pauser != "")
        return;
    bBare = Theirs[i] == "1" && bStill;
    if (!bOurs && !p.IsInState('GrowBack') && bBare != p.bHidden)
        SetBare(p, bBare);
    // (we have shown it bare, for the partner or in a save: ours has its spikes)
    if (bOurs && p.bHidden && !p.IsInState('GrowBack'))
        SetBare(p, false);
    if (!bOurs || !bPartner || !Mgr.LinkHasRoom())
        return;
    s = string(int(p.bHidden));
    if (s == Sent[i] && Mgr.Level.TimeSeconds - SentAt[i] < AGAIN)
        return;
    Said(i, s);
    Theirs[i] = "";
    Mgr.SendPeer("ET|"$plant$"|"$s);
}

// As its state GrowBack does it.
static function SetBare(SpikyPlant p, bool bBare)
{
    p.bHidden = bBare;
    if (p.noSpikesBush != None)
        p.noSpikesBush.Destroy();
    p.noSpikesBush = None;
    if (!bBare)
    {
        p.SetCollision(true, true, true);
        p.eVulnerableToSpell = SPELL_Diffindo;
        return;
    }
    p.SetCollision(false, false, false);
    p.eVulnerableToSpell = SPELL_None;
    p.noSpikesBush = p.Spawn(class'SpikyHeadnoSpikes', , , p.Location, p.Rotation);
    if (p.noSpikesBush == None)
        return;
    p.noSpikesBush.SetCollisionSize(p.CollisionRadius, p.CollisionHeight);
    p.noSpikesBush.DrawScale = p.DrawScale;
    p.noSpikesBush.AmbientGlow = p.AmbientGlow;
}

// It died in the partner's game: here, too, one withers in its place (as
// KillMaimDestroy does it).
static function Wither(SpikyPlant p)
{
    local SpikyBushNoThorns b;

    if (p.noSpikesBush != None)
        p.noSpikesBush.Destroy();
    p.bHidden = true;
    p.SetCollision(false, false, false);
    b = p.Spawn(class'SpikyBushNoThorns', , , p.Location, p.Rotation);
    if (b == None)
        return;
    b.SetCollisionSize(p.CollisionRadius, p.CollisionHeight);
    b.DrawScale = p.DrawScale;
}

// The host's game has none: all its figures go.
static function TakeAway(Tentacula t)
{
    local int k;

    for (k = 0; k < ArrayCount(t.limbs); k++)
        if (t.limbs[k] != None && !t.limbs[k].bDeleteMe)
        {
            if (t.limbs[k].spellBox != None)
                t.limbs[k].spellBox.Destroy();
            if (t.limbs[k].headBox != None)
                t.limbs[k].headBox.Destroy();
            t.limbs[k].Destroy();
        }
}

static function string CutsOf(string s)
{
    local int k;
    local string r;

    for (k = 0; k < Len(s); k++)
        if (At(s, k) == CUT)
            r = r$CUT;
        else
            r = r$REST;
    return r;
}

// As a spell does it (TentaculaSpell), which an arm lying stunned refuses.
static function CutOff(TentaculaLimb a)
{
    if (!a.bGood || a.spellBox == None || a.spellBox.bDeleteMe)
        return;
    a.GotoState('');
    a.spellBox.HandleSpellDiffindo();
}

static function Show(TentaculaLimb a, int does, int was)
{
    switch (does)
    {
        case STRIKE:
            a.GotoState('');
            a.PlaySoundAttack();
            a.PlayAnim('Attack');
            break;
        case STUN:
            a.GotoState('stateStun');
            break;
        case STUNNED:
            if (!a.IsInState('stateStun') && !a.IsInState('stateStunned'))
                a.GotoState('stateStunned');
            break;
        case WAKES:
            a.GotoState('stateWake');
            break;
        case REST:
            if (was == STRIKE)
                a.GotoState('stateBackToIdle');
            else if (a.IsInState('stateStun') || a.IsInState('stateStunned'))
                a.GotoState('stateWake');
            break;
    }
}

// Ours (again, or after a load): it acts by itself.
static function Release(Tentacula t, TentaculaLimb a, int was)
{
    local bool bLong;

    // (from a save made while we only showed it: it would sleep too long)
    bLong = a.MinStunnedTime > t.LimbTimeStunned.Max && (a.IsInState('stateStun') || a.IsInState('stateStunned'));
    a.MinStunnedTime = t.LimbTimeStunned.Min;
    a.MaxStunnedTime = t.LimbTimeStunned.Max;
    if (was == STUN || was == STUNNED || bLong)
        a.GotoState('stateWake');
    else if (a.GetStateName() == '' || a.GetStateName() == a.Class.Name)
        a.GotoState('stateBackToIdle');
}

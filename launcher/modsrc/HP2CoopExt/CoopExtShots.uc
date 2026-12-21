//================================================================================
// CoopExtShots - what enemies throw and shoot, in both games.
//
// An enemy is run in one game only (CoopExtFoes); its copy in the other game
// does not think, so it does not shoot either. What the enemy really shoots
// there (fire, spikes, twigs, poison clouds, a Horklump's head) is sent here
// (EP) and the same thing flies in the other game from the copy, on the same
// path. It hurts whoever it hits in that game: a player who walks into the
// shot meant for the partner is hit, as in the partner's game.
//
// From the partner only: a number from our own list of these things (never a
// class name), an enemy of this map the partner runs and that shoots this
// kind, a place near it, a speed in range; at most SHOT_RATE a second, and
// never more than 32 at once (a Horklump leaves one head and one stem). Damage and the rest come from
// our own copy of the enemy, not from the partner.
//================================================================================

class CoopExtShots extends Object;

const NUM_KINDS = 7;
const SCAN_EVERY = 0.05;
const NEAR_FOE = 450.0;       // a shot belongs to the enemy this near
const NEAR_CRAB = 150.0;      // small fire starts at the crab itself (farther: a large one burst)
const MAX_FROM_FOE = 650.0;   // a shot from the partner this far from it is not taken
const SHOT_RATE = 20.0;
const SHOT_BURST = 40.0;
const SHOT_LIFE = 20.0;       // a shot from the partner is gone after this at the latest
const HOLD_TICKS = 3;         // the shot's own start would set its path again

var CoopManager Mgr;
var CoopKeep Kept;
var CoopExtFoes Foes;
var LevelInfo ForLevel;

var int SeenNext;
var vector MirrorVel[32];
var byte MirrorHold[32];
var int MirrorNext;
var byte Left[128];           // bits: the head and the stem this Horklump has left here
var float ScanAt, Tokens, TokensAt;

function Init(CoopManager m, CoopExtFoes f)
{
    Mgr = m;
    Foes = f;
}

static function class<Actor> Kind(int k)
{
    switch (k)
    {
        case 0: return class'spellFireSmall';
        case 1: return class'spellFireLarge';
        case 2: return class'SpikyPlantSpike';
        case 3: return class'BowTruckleTwig';
        case 4: return class'PoisonCloud';
        case 5: return class'HorklumpsHead';
        case 6: return class'HorklumpsStem';
    }
    return None;
}

static function int KindOf(Actor a)
{
    local class c;

    // (asked for every actor of the level: no calls)
    c = a.Class;
    if (c == class'spellFireSmall')
        return 0;
    if (c == class'spellFireLarge')
        return 1;
    if (c == class'SpikyPlantSpike')
        return 2;
    if (c == class'BowTruckleTwig')
        return 3;
    if (c == class'PoisonCloud')
        return 4;
    if (c == class'HorklumpsHead')
        return 5;
    if (c == class'HorklumpsStem')
        return 6;
    return -1;
}

function bool Known(Actor a)
{
    local int i;

    for (i = 0; i < ArrayCount(Kept.Seen); i++)
        if (Kept.Seen[i] == a)
            return true;
    for (i = 0; i < ArrayCount(Kept.Mirror); i++)
        if (Kept.Mirror[i] == a)
            return true;
    return false;
}

function Remember(Actor a)
{
    Kept.Seen[SeenNext] = a;
    SeenNext = (SeenNext + 1) % ArrayCount(Kept.Seen);
}

// on its way: fire has its speed after its first moment, a twig once thrown
static function bool Ready(Actor a, int k)
{
    if (k <= 1)
        return VSize(a.Velocity) > 0;
    if (k == 3)
        return a.Physics == PHYS_Falling && a.bCollideActors;
    return true;
}

function Tick(float dt)
{
    local Actor a;
    local int i, k;

    if (Mgr.Player == None)
        return;
    if (ForLevel != Mgr.Level)
    {
        ForLevel = Mgr.Level;
        for (i = 0; i < ArrayCount(Kept.Seen); i++)
            Kept.Seen[i] = None;
        for (i = 0; i < ArrayCount(Kept.Mirror); i++)
            Kept.Mirror[i] = None;
        for (i = 0; i < ArrayCount(Left); i++)
            Left[i] = 0;
        ScanAt = 0;
    }
    // a partner's shot keeps the partner's path over its own start
    for (i = 0; i < ArrayCount(Kept.Mirror); i++)
        if (MirrorHold[i] > 0)
        {
            MirrorHold[i]--;
            if (Kept.Mirror[i] != None && !Kept.Mirror[i].bDeleteMe)
                Kept.Mirror[i].Velocity = MirrorVel[i];
        }
    if (Mgr.Level.TimeSeconds < ScanAt)
        return;
    ScanAt = Mgr.Level.TimeSeconds + SCAN_EVERY;
    if (!Foes.bPartnerHere || !Foes.bShooters || Mgr.InCutscene())
        return;
    foreach Mgr.DynamicActors(class'Actor', a)
    {
        k = KindOf(a);
        if (k < 0 || a.bDeleteMe || Known(a) || !Ready(a, k))
            continue;
        Remember(a);
        // the small fires of a large one that burst: the partner's burst there
        if (k == 0 && firecrabLarge(a.Owner) != None)
            continue;
        if (k == 0)
            i = Foes.ShooterOf(a, NEAR_CRAB, k);
        else
            i = Foes.ShooterOf(a, NEAR_FOE, k);
        if (i < 0 || Foes.bMine[i] == 0)
            continue;
        Mgr.SendPeer("EP|"$k$"|"$Foes.FName[i]$"|"$int(a.Location.X)$"|"$int(a.Location.Y)$"|"$int(a.Location.Z)
            $"|"$int(a.Velocity.X)$"|"$int(a.Velocity.Y)$"|"$int(a.Velocity.Z)
            $"|"$(a.Rotation.Pitch & 65535)$"|"$(a.Rotation.Yaw & 65535)$"|"$(a.Rotation.Roll & 65535)
            $"|"$int(a.Owner != None)$"|"$a.DrawScale);
    }
}

function bool PeerMessage(out string parts[24], int n)
{
    local int k, i;
    local vector L, V;
    local rotator R;
    local Actor a, old;
    local HChar f;

    if (parts[2] != "EP")
        return false;
    if (n < 15 || Mgr.Player == None || ForLevel != Mgr.Level || !Foes.PartnerHere() || Mgr.InCutscene())
        return true;
    Tokens = FMin(SHOT_BURST, Tokens + (Mgr.Level.TimeSeconds - TokensAt) * SHOT_RATE);
    TokensAt = Mgr.Level.TimeSeconds;
    if (Tokens < 1)
        return true;
    Tokens -= 1;
    k = int(parts[3]);
    if (k < 0 || k >= NUM_KINDS || parts[3] != string(k))
        return true;
    i = Foes.FindFoe(parts[4]);
    // only from an enemy the host gave the partner
    if (i < 0 || Foes.bMine[i] != 0 || (Foes.FShots[i] & (1 << k)) == 0)
        return true;
    if (k >= 5 && (Left[i] & (1 << (k - 5))) != 0)
        return true;
    L.X = class'CoopManager'.static.PeerFloat(parts[5], 1000000);
    L.Y = class'CoopManager'.static.PeerFloat(parts[6], 1000000);
    L.Z = class'CoopManager'.static.PeerFloat(parts[7], 1000000);
    if (VSize(L - Foes.FoePlace(i)) > MAX_FROM_FOE)
        return true;
    V.X = class'CoopManager'.static.PeerFloat(parts[8], 3000);
    V.Y = class'CoopManager'.static.PeerFloat(parts[9], 3000);
    V.Z = class'CoopManager'.static.PeerFloat(parts[10], 3000);
    R.Pitch = int(parts[11]) & 65535;
    R.Yaw = int(parts[12]) & 65535;
    R.Roll = int(parts[13]) & 65535;
    if (Foes.Alive(i))
        f = Kept.Foes[i];
    if (parts[14] == "1" && f != None)
        a = Mgr.Spawn(Kind(k), f,, L, R);
    else
        a = Mgr.Spawn(Kind(k),,, L, R);
    if (a == None)
        return true;
    Setup(a, k, f, V);
    if (n >= 16)
        a.DrawScale = FClamp(class'CoopManager'.static.PeerFloat(parts[15], 10), 0.05, 5.0);
    if (k >= 5)
        Left[i] = Left[i] | (1 << (k - 5));
    else if (a.LifeSpan <= 0 || a.LifeSpan > SHOT_LIFE)
        a.LifeSpan = SHOT_LIFE;
    old = Kept.Mirror[MirrorNext];
    if (old != None && !old.bDeleteMe)
    {
        if (KindOf(old) >= 5)
            Remember(old);
        else
            old.Destroy();
    }
    Kept.Mirror[MirrorNext] = a;
    MirrorVel[MirrorNext] = V;
    MirrorHold[MirrorNext] = HOLD_TICKS;
    MirrorNext = (MirrorNext + 1) % ArrayCount(Kept.Mirror);
    return true;
}

// What the enemy's own code sets on it, from our copy of that enemy.
function Setup(Actor a, int k, HChar f, vector V)
{
    local firecrabLarge big;
    local spellFireLarge fl;
    local SpikyPlantSpike sp;
    local BowTruckleTwig tw;
    local Bowtruckle bt;
    local PoisonCloud pc;
    local Horklumps hk;

    a.Velocity = V;
    big = firecrabLarge(f);
    if (k == 0)
    {
        if (big != None)
            spellFireSmall(a).iDamage = big.smallSpellDamage;
        else if (firecrabSmall(f) != None)
            spellFireSmall(a).iDamage = firecrabSmall(f).SpellDamage;
    }
    else if (k == 1 && big != None)
    {
        fl = spellFireLarge(a);
        fl.iDamage = big.largeSpellDamage;
        fl.smallDamage = big.smallSpellDamage;
        fl.GrenadeRadius = big.GrenadeRadius;
        fl.GrenadeBounceInterval = big.GrenadeBounceInterval;
        fl.GrenadeGravity = big.GrenadeGravity;
        fl.GrenadeExplosionGravity = big.GrenadeExplosionGravity;
        fl.fIncreaseHitTimeDistance = big.fLargeIncreaseHitTimeDistance;
        fl.fHitTimeIncrement = big.fLargeHitTimeIncrement;
    }
    else if (k == 2 && SpikyPlant(f) != None)
    {
        sp = SpikyPlantSpike(a);
        sp.iDamage = SpikyPlant(f).SpikeDamage;
        sp.Lift = SpikyPlant(f).SpikeLift;
        sp.Speed = SpikyPlant(f).SpikeSpeed;
    }
    else if (k == 3)
    {
        tw = BowTruckleTwig(a);
        bt = Bowtruckle(f);
        if (bt != None)
        {
            tw.Mesh = bt.GetRandomMesh();
            tw.Particles = bt.Particles.Twig;
            tw.Damage = bt.Damage.ByTwig;
            tw.MaxLiveTime = bt.ThrowTime + 0.5;
        }
        tw.SetPhysics(PHYS_Falling);
        tw.SetCollision(true, false, true);
        tw.bCollideWorld = true;
        tw.Velocity = V;
        tw.GotoState('stateBeingThrown');
    }
    else if (k == 4)
    {
        pc = PoisonCloud(a);
        hk = Horklumps(f);
        if (hk != None)
        {
            pc.fLifetime = hk.cloudLifetime;
            pc.iDamage = hk.cloudDamage;
            pc.collideRadius = hk.cloudRadius;
            pc.DamageInterval = hk.cloudDamageInterval;
        }
    }
}

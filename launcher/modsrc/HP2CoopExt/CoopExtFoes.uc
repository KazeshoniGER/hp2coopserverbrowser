//================================================================================
// CoopExtFoes - the same enemies for both players.
//
// The host decides. The game's enemies only go after the player of their
// own game, so an enemy is run in the game of the player it fights: the
// host gives each enemy to the player nearer to it (EO, only the host
// sends it; the guest never decides). That game moves it, hits it and lets
// it die, and sends where it is, which way it looks, its animation and its
// health (EN). In the other game the enemy is a copy: its own thinking is
// off (no state, no Tick, Timer, Touch, Bump, ...), it only shows what the
// game that runs it sends, so both games show it at the same place, doing
// the same, against the same player. What it throws or shoots is mirrored
// by CoopExtShots and hurts whoever it hits there. Spells (they fly in both
// games, CoopManager) hit the copy with their effects but without damage,
// the damage is done once, in the game that runs the enemy. An enemy that
// dies there dies in the other game too (ED); a partner who comes onto our
// map gets the dead ones. When the host gives an enemy back to us, it goes
// on with what it was doing when it became a copy.
//
// From the partner only: names of enemies of this map, numbers in range, a
// place near where our copy is; and only for enemies the host gave to the
// partner (the guest's EN and ED for the host's enemies are ignored).
// Nothing is spawned.
//================================================================================

class CoopExtFoes extends Object;

const MAX_FOES = 128;
const SEND_EVERY = 0.15;
const KEEPALIVE = 1.0;        // an enemy of ours goes again at least this often
const OWN_MARGIN = 150.0;     // nearer by this much before an enemy changes sides
const SEND_BATCH = 16;
const OWNER_EVERY = 2.0;       // the host repeats who runs an enemy (lost packets)
const SNAP_DIST = 400.0;      // further off than this: put it there at once
const MAX_JUMP = 2500.0;      // a place from the partner this far off is not taken
const FOE_RATE = 200.0;
const FOE_BURST = 300.0;
const GONE_KEEP = 3.0;        // a dead enemy's place still counts this long (CoopExtShots)

var CoopManager Mgr;
var CoopKeep Kept;
var CoopExtMatch Match;
var LevelInfo ForLevel;

var string FName[128];
var byte bMine[128];          // we run it (the host's decision)
var byte OwnSent[128];        // host: owner last sent (1 us, 2 partner), 0 none
var float OwnSentAt[128];
var byte bGone[128];          // died (here or at the partner's)
var byte bGoneSent[128];
var vector SentLoc[128];
var int SentYaw[128], SentHealth[128];
var float SentAt[128];
var name SentAnim[128];
var byte bCopy[128];          // its own thinking is off, it shows the partner's
var name SavedState[128];     // its state when it became a copy
var byte SavedPhys[128];
var name CopyState[128];      // the game's name for "no state" (class name)
var vector GoalLoc[128];      // where the partner's game has it
var byte bGoal[128];
var vector LastLoc[128];
var float GoneAt[128];
var string KnownAnims[255];   // animation names from the partner (bounded)
var int NumKnownAnims;
var int NumFoes;
var int FShots[128];          // what it can shoot: bits of CoopExtShots.Kind
var int FullHealth[128];
var int FDrops[128];          // the item it drops (CoopExtGoodies.Kind), -1: none
var float DropsLeft[128];     // how many the partner may still say it dropped (beans come back slowly)
var float DropAt[128];
var byte bRan[128];           // bMine at the last look, and when it changed
var float SwitchAt[128];
var float FHeight[128];
var bool bShooters;           // one of them shoots at all
var float ScanAt, ListAt;
var bool bPartnerHere;
var float Tokens, TokensAt;

function Init(CoopManager m, CoopExtMatch ma)
{
    Mgr = m;
    Match = ma;
    LevelReset();
}

function LevelReset()
{
    ForLevel = None;
    NumFoes = 0;
    bShooters = false;
    ScanAt = 0;
    ListAt = 0;
    bPartnerHere = false;
}

static function bool IsFoe(Actor a)
{
    return a.IsA('firecrab') || a.IsA('CornishPixie') || a.IsA('GNOME') || a.IsA('Spider')
        || a.IsA('orangesnail') || a.IsA('Bowtruckle') || a.IsA('Horklumps') || a.IsA('Imp')
        || a.IsA('SpikyPlant') || a.IsA('Tentacula');
}

function int FindFoe(string s)
{
    local int i;

    for (i = 0; i < NumFoes; i++)
        if (FName[i] == s)
            return i;
    return -1;
}

// It ran in our game (or in the partner's) until a moment ago: what it
// dropped then may still be on its way.
function bool RanHere(int i, bool bHere)
{
    return (bMine[i] != 0) == bHere || bRan[i] != bMine[i] || Mgr.Level.TimeSeconds - SwitchAt[i] < 2.0;
}

// One more drop of an enemy the partner runs. False: more than it can have.
function bool TakeDrop(int i)
{
    if (FDrops[i] == 0)
        DropsLeft[i] = FMin(60, DropsLeft[i] + (Mgr.Level.TimeSeconds - DropAt[i]) * 0.5);
    DropAt[i] = Mgr.Level.TimeSeconds;
    if (DropsLeft[i] < 1)
        return false;
    DropsLeft[i] -= 1;
    return true;
}

// What an enemy throws or shoots: bits of CoopExtShots.Kind.
static function int ShotsOf(Actor a)
{
    if (a.IsA('firecrab'))
        return 1 + 2;
    if (a.IsA('SpikyPlant'))
        return 4;
    if (a.IsA('Bowtruckle'))
        return 8;
    if (a.IsA('Horklumps'))
        return 16 + 32 + 64;
    return 0;
}

// New enemies (spawned during play) join the list.
function AddNew()
{
    local HChar c;
    local int i;

    foreach Mgr.AllActors(class'HChar', c)
    {
        if (NumFoes >= MAX_FOES)
            break;
        if (!IsFoe(c))
            continue;
        for (i = 0; i < NumFoes; i++)
            if (Kept.Foes[i] == c)
                break;
        if (i < NumFoes)
            continue;
        Kept.Foes[NumFoes] = c;
        FName[NumFoes] = string(c.Name);
        // until the host says otherwise, the host runs it
        bMine[NumFoes] = byte(Mgr.bIsHost);
        OwnSent[NumFoes] = 0;
        bGone[NumFoes] = 0;
        bGoneSent[NumFoes] = 0;
        bCopy[NumFoes] = 0;
        bGoal[NumFoes] = 0;
        LastLoc[NumFoes] = c.Location;
        SentAt[NumFoes] = -100;
        FShots[NumFoes] = ShotsOf(c);
        FHeight[NumFoes] = c.CollisionHeight;
        FDrops[NumFoes] = -1;
        DropAt[NumFoes] = Mgr.Level.TimeSeconds;
        SwitchAt[NumFoes] = -100;
        bRan[NumFoes] = bMine[NumFoes];
        if (c.IsA('GNOME'))
        {
            FDrops[NumFoes] = 0;
            DropsLeft[NumFoes] = 60;
        }
        else if (c.IsA('Bowtruckle'))
        {
            FDrops[NumFoes] = 8;
            DropsLeft[NumFoes] = 1;
        }
        bShooters = bShooters || FShots[NumFoes] != 0;
        FullHealth[NumFoes] = Max(1, Max(c.Health, c.default.Health));
        NumFoes++;
    }
}

// The partner gets everything again.
function LinkReset()
{
    bPartnerHere = false;
}

function bool PartnerHere()
{
    return Mgr.bConnected && Mgr.RemoteMap == Mgr.MapName()
        && Mgr.Level.TimeSeconds - Mgr.LastRecvTime < 2.0
        && !Match.Playing() && !Match.Watching();
}

static function int YawDiff(int a, int b)
{
    local int d;

    d = (a - b) & 65535;
    if (d > 32768)
        d = 65536 - d;
    return d;
}

function Tick(float dt)
{
    local int i, sent;
    local HChar p;
    local float now, dMe, dPa;
    local bool here;

    if (Mgr.Player == None)
        return;
    now = Mgr.Level.TimeSeconds;
    if (ForLevel != Mgr.Level)
    {
        LevelReset();
        ForLevel = Mgr.Level;
    }
    if (now >= ListAt)
    {
        ListAt = now + 2.0;
        AddNew();
    }
    MoveCopies(dt);
    if (now < ScanAt)
        return;
    ScanAt = now + SEND_EVERY;
    here = PartnerHere();
    if (here && !bPartnerHere)
        for (i = 0; i < NumFoes; i++)
        {
            bGoneSent[i] = 0;   // the partner gets the dead ones again
            OwnSent[i] = 0;     // ... and who runs which
        }
    // alone (partner away, other map, a duel or match): every enemy is ours
    if (!here)
        for (i = 0; i < NumFoes; i++)
        {
            bMine[i] = 1;
            Live(i);
        }
    else if (!bPartnerHere && !Mgr.bIsHost)
        for (i = 0; i < NumFoes; i++)
            bMine[i] = 0;       // the host's again until it says otherwise
    bPartnerHere = here;
    for (i = 0; i < NumFoes; i++)
    {
        if (bRan[i] != bMine[i])
        {
            bRan[i] = bMine[i];
            SwitchAt[i] = now;
        }
        p = Kept.Foes[i];
        if (bGone[i] == 0 && (p == None || p.bDeleteMe))
        {
            bGone[i] = 1;
            GoneAt[i] = now;
        }
        if (bGone[i] != 0)
        {
            if (here && bGoneSent[i] == 0 && sent < SEND_BATCH && Mgr.LinkHasRoom())
            {
                bGoneSent[i] = 1;
                Mgr.SendPeer("ED|"$FName[i]);
                sent++;
            }
            continue;
        }
        if (!here || p.bHidden || Mgr.InCutscene())
            continue;
        LastLoc[i] = p.Location;
        if (Mgr.bIsHost && Mgr.RecvCount > 0)
        {
            // the host decides: the nearer player who is not unconscious
            dMe = VSize(p.Location - Mgr.Player.Location);
            dPa = VSize(p.Location - Mgr.RLoc);
            if (Mgr.bRemoteDowned && !Mgr.bDowned)
                bMine[i] = 1;
            else if (Mgr.bDowned && !Mgr.bRemoteDowned)
                bMine[i] = 0;
            else if (bMine[i] != 0 && dMe > dPa + OWN_MARGIN)
                bMine[i] = 0;
            else if (bMine[i] == 0 && dPa > dMe + OWN_MARGIN)
                bMine[i] = 1;
            if (sent < SEND_BATCH && Mgr.LinkHasRoom() && (OwnSent[i] != 2 - bMine[i] || now - OwnSentAt[i] >= OWNER_EVERY))
            {
                OwnSent[i] = 2 - bMine[i];
                OwnSentAt[i] = now;
                Mgr.SendPeer("EO|"$FName[i]$"|"$(1 - bMine[i]));
                sent++;
            }
        }
        if (bMine[i] == 0)
        {
            Copy(i);
            continue;
        }
        Live(i);
        if (sent >= SEND_BATCH)
            continue;
        if (VSize(p.Location - SentLoc[i]) < 10.0 && YawDiff(p.Rotation.Yaw, SentYaw[i]) < 1000
            && p.Health == SentHealth[i] && p.AnimSequence == SentAnim[i] && now - SentAt[i] < KEEPALIVE)
            continue;
        SentLoc[i] = p.Location;
        SentYaw[i] = p.Rotation.Yaw & 65535;
        SentHealth[i] = p.Health;
        SentAnim[i] = p.AnimSequence;
        SentAt[i] = now;
        Mgr.SendPeer("EN|"$FName[i]$"|"$int(p.Location.X)$"|"$int(p.Location.Y)$"|"$int(p.Location.Z)
            $"|"$SentYaw[i]$"|"$p.Health$"|"$p.AnimSequence$"|"$p.AnimRate$"|"$p.AnimFrame$"|"$int(p.bAnimLoop));
        sent++;
    }
}

// EN / ED from the partner. True if it was one of ours.
function bool PeerMessage(out string parts[24], int n)
{
    local int i, h;
    local HChar p;
    local vector L;
    local rotator R;
    local float d;
    local name A;

    if (parts[2] != "EN" && parts[2] != "ED" && parts[2] != "EO")
        return false;
    if (n < 4 || Mgr.Player == None || ForLevel != Mgr.Level || !PartnerHere())
        return true;
    Tokens = FMin(FOE_BURST, Tokens + (Mgr.Level.TimeSeconds - TokensAt) * FOE_RATE);
    TokensAt = Mgr.Level.TimeSeconds;
    if (Tokens < 1)
        return true;
    Tokens -= 1;
    i = FindFoe(parts[3]);
    if (i < 0 || bGone[i] != 0)
        return true;
    p = Kept.Foes[i];
    if (p == None || p.bDeleteMe)
        return true;
    if (parts[2] == "EO")
    {
        // who runs it: only the host's word counts
        if (!Mgr.bIsHost && n >= 5)
            bMine[i] = byte(parts[4] == "1");
        return true;
    }
    // the host takes the guest's word only for enemies it gave the guest (a
    // defeat may still be on its way when the host takes one back)
    if (Mgr.bIsHost && bMine[i] != 0 && (parts[2] != "ED" || !RanHere(i, false)))
        return true;
    if (parts[2] == "ED")
    {
        bGone[i] = 1;
        bGoneSent[i] = 1;
        GoneAt[i] = Mgr.Level.TimeSeconds;
        LastLoc[i] = p.Location;
        Mgr.LogMsg("enemy "$FName[i]$" defeated in "$Mgr.RemoteName$"'s game");
        p.Destroy();
        return true;
    }
    if (n < 13 || bMine[i] != 0 || bCopy[i] == 0 || Mgr.InCutscene())
        return true;
    L.X = class'CoopManager'.static.PeerFloat(parts[4], 1000000);
    L.Y = class'CoopManager'.static.PeerFloat(parts[5], 1000000);
    L.Z = class'CoopManager'.static.PeerFloat(parts[6], 1000000);
    d = VSize(L - p.Location);
    if (d > MAX_JUMP)
        return true;
    if (d > SNAP_DIST)
        Place(i, L);
    GoalLoc[i] = L;
    bGoal[i] = 1;
    R = p.Rotation;
    R.Yaw = int(parts[7]) & 65535;
    p.SetRotation(R);
    p.DesiredRotation = R;
    // the game that runs it knows its health; not 0: dying is ED (the
    // game's own death there)
    h = Clamp(int(parts[8]), 1, FullHealth[i] * 3);   // (another difficulty there)
    p.Health = h;
    A = FoeAnim(parts[9]);
    if (A != '' && p.HasAnim(A))
    {
        if (A != p.AnimSequence)
        {
            if (parts[12] == "1")
                p.LoopAnim(A);
            else
                p.PlayAnim(A);
            p.AnimFrame = FClamp(class'CoopManager'.static.PeerFloat(parts[11], 1), 0, 1);
        }
        p.AnimRate = class'CoopManager'.static.PeerFloat(parts[10], 100);
        p.bAnimLoop = parts[12] == "1";
    }
    return true;
}

// Animation names from the partner: safe characters, at most 255 of them.
function name FoeAnim(string s)
{
    local int i;

    if (s == "" || s == "None" || Len(s) > 32 || !class'CoopManager'.static.SafeMapName(s))
        return '';
    for (i = 0; i < NumKnownAnims; i++)
        if (KnownAnims[i] == s)
            return name(s);
    if (NumKnownAnims >= ArrayCount(KnownAnims))
        return '';
    KnownAnims[NumKnownAnims++] = s;
    return name(s);
}

function bool Alive(int i)
{
    return i >= 0 && i < NumFoes && bGone[i] == 0 && Kept.Foes[i] != None && !Kept.Foes[i].bDeleteMe;
}

// The enemy that shot a (kind k): its owner, else the nearest that shoots
// this kind; one that died a moment ago counts where it was. A Horklump's
// head and stem (5, 6) come only from a dead one. -1: none near.
function int ShooterOf(Actor a, float maxDist, int k)
{
    local int i, best;
    local float d, bestD;
    local vector L;

    L = a.Location;
    if (a.Owner != None)
        for (i = 0; i < NumFoes; i++)
            if (Kept.Foes[i] == a.Owner)
                return i;

    best = -1;
    bestD = maxDist;
    for (i = 0; i < NumFoes; i++)
    {
        if ((FShots[i] & (1 << k)) == 0)
            continue;
        if (Alive(i))
        {
            if (k >= 5)
                continue;
            d = VSize(Kept.Foes[i].Location - L);
        }
        else if (bGone[i] == 0 || Mgr.Level.TimeSeconds - GoneAt[i] < GONE_KEEP)
            d = VSize(LastLoc[i] - L);
        else
            continue;
        if (d < bestD)
        {
            bestD = d;
            best = i;
        }
    }
    return best;
}

function vector FoePlace(int i)
{
    if (Alive(i))
        return Kept.Foes[i].Location;
    return LastLoc[i];
}

// Copies glide to where the partner's game has them; a snail's copy leaves
// its trail as the game does (stepping on it hurts, as there).
function MoveCopies(float dt)
{
    local int i;
    local HChar p;
    local vector d;

    for (i = 0; i < NumFoes; i++)
    {
        if (bCopy[i] == 0 || !Alive(i))
            continue;
        p = Kept.Foes[i];
        if (bGoal[i] != 0)
        {
            d = GoalLoc[i] - p.Location;
            if (VSize(d) > 1.0)
                Place(i, p.Location + d * FMin(1.0, dt * 10.0));
        }
        if (orangesnail(p) != None)
            orangesnail(p).DoTrailUpdates(dt);
    }
}

// One that walks stands on our floor (the partner's place can be a little
// off, or inside the floor, where the game does not put it at all).
function Place(int i, vector L)
{
    local HChar p;
    local vector HitL, HitN;

    p = Kept.Foes[i];
    if (SavedPhys[i] == 1 && p.Trace(HitL, HitN, L - vect(0,0,120), L + vect(0,0,40), false) != None)
        L.Z = HitL.Z + p.CollisionHeight;
    if (!p.SetLocation(L))
        p.SetLocation(L + vect(0,0,4));
}

// Its own thinking off: the partner's game runs it.
function Copy(int i)
{
    local HChar p;

    p = Kept.Foes[i];
    if (bCopy[i] != 0)
    {
        // a cutscene let it go: off again
        if (p.GetStateName() != CopyState[i] && !Mgr.InCutscene())
            Freeze(i);
        return;
    }
    SavedState[i] = p.GetStateName();
    SavedPhys[i] = p.Physics;
    bCopy[i] = 1;
    bGoal[i] = 0;
    Freeze(i);
}

function Freeze(int i)
{
    local HChar p;

    p = Kept.Foes[i];
    p.GotoState('');
    p.Acceleration = vect(0,0,0);
    p.Velocity = vect(0,0,0);
    p.SetPhysics(PHYS_None);
    p.Disable('Tick');
    p.Disable('Timer');
    p.Disable('Touch');
    p.Disable('UnTouch');
    p.Disable('Bump');
    p.Disable('HitWall');
    p.Disable('Landed');
    p.Disable('Falling');
    p.Disable('SeePlayer');
    p.Disable('HearNoise');
    p.Disable('EnemyNotVisible');
    p.Disable('AnimEnd');
    p.Disable('EndedRotation');
    p.Disable('ZoneChange');
    CopyState[i] = p.GetStateName();
}

// Ours again: it goes on where it was when it became a copy.
function Live(int i)
{
    local HChar p;

    if (bCopy[i] == 0)
        return;
    bCopy[i] = 0;
    if (!Alive(i))
        return;
    p = Kept.Foes[i];
    p.Enable('Tick');
    p.Enable('Timer');
    p.Enable('Touch');
    p.Enable('UnTouch');
    p.Enable('Bump');
    p.Enable('HitWall');
    p.Enable('Landed');
    p.Enable('Falling');
    p.Enable('SeePlayer');
    p.Enable('HearNoise');
    p.Enable('EnemyNotVisible');
    p.Enable('AnimEnd');
    p.Enable('EndedRotation');
    p.Enable('ZoneChange');
    switch (SavedPhys[i])
    {
        case 0: p.SetPhysics(PHYS_None); break;
        case 1: p.SetPhysics(PHYS_Walking); break;
        case 2: p.SetPhysics(PHYS_Falling); break;
        case 3: p.SetPhysics(PHYS_Swimming); break;
        case 4: p.SetPhysics(PHYS_Flying); break;
        case 5: p.SetPhysics(PHYS_Rotating); break;
        case 10: p.SetPhysics(PHYS_Spider); break;
        default: p.SetPhysics(PHYS_Falling); break;
    }
    if (SavedState[i] == p.Class.Name || SavedState[i] == '')
        p.GotoState('');
    else
        p.GotoState(SavedState[i]);
}

// A spell hits a's copy in our game: true when another game runs that
// enemy, so the hit shows its effects here without damage (the damage is
// done there, where the same spell flies too).
function bool ShownOnly(Actor a)
{
    local int i;

    if (a == None || !bPartnerHere || !IsFoe(a))
        return false;
    for (i = 0; i < NumFoes; i++)
        if (Kept.Foes[i] == a)
            return bMine[i] == 0 && bGone[i] == 0;
    return false;
}

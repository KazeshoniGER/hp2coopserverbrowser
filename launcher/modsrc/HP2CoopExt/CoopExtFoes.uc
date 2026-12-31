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
// Peeves in the Skurge challenge (BossRailMove) fights both players: while
// the fight is on, the host gives him to one player and after BOSS_TURN
// seconds to the other. His "health" here is the hits he can still take.
// When he is beaten in the game that runs him, the other one gets EB and
// ends its fight the way the game does. Aragog likewise, once down from the
// web; he changes sides only between two attacks. So does the Basilisk, in
// both of its fights; it also says when it is out of sight, at which hole it
// comes up, and what its neck does (it moves apart from the body).
//
// Spiders from the map's spawners come at random, so only the host's game
// lets them come (ES); the guest's own are taken away, and the guest makes
// the host's: under the host's name, at the same spawner of its own map.
//
// Guards who look for the player (Slytherin common room) are enemies here,
// too: each looks for the player nearer to it. When one catches a player, the
// others stop in both games (GC), as the game does it, and the scene that
// follows plays for both.
//
// From the partner only: names of enemies of this map, numbers in range, a
// place near where our copy is; and only for enemies the host gave to the
// partner (the guest's EN and ED for the host's enemies are ignored).
// Only spiders are spawned (one of SpiderKind, at a spawner of this map,
// from the host only, never more than the list holds).
//================================================================================

class CoopExtFoes extends Object;

const BEAT_AGAIN = 60.0;      // a boss beaten so long ago at most is told again after a break ...
const BEAT_LATE = 10.0;       // ... and the host takes the word for so long
const MAX_FOES = 128;
const SEND_EVERY = 0.15;
const LEAD = 0.1;             // a copy trails its goal by this (MoveCopies) ...
const LEAD_MOST = 0.4;        // ... and goes on without word for so long
const FLIES_AT_MOST = 800.0;
const KEEPALIVE = 1.0;        // an enemy of ours goes again at least this often
const OWN_MARGIN = 150.0;     // nearer by this much before an enemy changes sides
const TOGETHER = 300.0;       // the players this near to each other: neither is nearer to an enemy ...
const SHARE_REACH = 1500.0;   // ... so those around go for one and the other in turn
const SEND_BATCH = 24;        // (below FOE_RATE)
const ASK_EVERY = 0.1;        // guest: asks for an enemy it does not have
const ASK_AGAIN = 3.0;        // ... or whether the host has this one, too
const ASK_BATCH = 4;
const OWNER_EVERY = 2.0;       // the host repeats who runs an enemy (lost packets)
const BLOCKED_OFF = 60.0;     // a copy that cannot get nearer than this has something in its way
const SNAP_DIST = 400.0;      // further off than this: put it there at once
const MAX_JUMP = 2500.0;      // a place from the guest this far off is not taken: ours counts ...
const BACK_FOR = 3.0;         // ... and we run it so long
const EAT_REACH = 400.0;      // a gnome eats a Horklump this near
const PUSHED_OFF = 10.0;      // the game moved a copy this far aside: it did not fit there
const FOE_RATE = 200.0;
const FOE_BURST = 300.0;
const BOSS_TURN = 9.0;        // so long a boss goes for one player
const BOSS_HIT_EVERY = 0.7;   // hits a partner may report: one in this time, a few at once
const BOSS_HITS_SPARE = 2.0;
const PIT_EDGE = 500.0;       // from the middle of Aragog's pit
const BOSS_LATE = 10.0;       // Aragog (the Basilisk: twice this) changes sides after this even within an attack
const UNKNOWN_AFTER = 5.0;    // guest: an enemy the host has not named for so long: is it there?
const REUSE_AFTER = 10.0;     // the entry of a dead spider from a spawner is free then
const CUT_REACH = 4096.0;     // the guest cuts arms only this near to them
const CUT_EARLY = 15.0;       // ... unless they were here before us
const CATCH_REACH = 500.0;    // the partner's figure this near its guard was caught
const CATCH_EVERY = 5.0;
const GRAB_TIME = 3.0;         // guest: we have picked it up, the host's word is on its way
const GRAB_REACH = 600.0;
const SPIDERS_EACH = 40;      // guest: so many living ones of one spawner, and of all
const SPIDERS_ALL = 80;
// what an enemy is doing (EN, EO); above these bits: the hits it still takes
const DOES_BEAN = 1;          // a gnome with a bean in its hand
const DOES_LIE = 2;           // stunned: can be picked up
const DOES_BACK = 4;          // a crab on its back
const DOES_STAY = 8;          // ... for good; a large spider that is beaten
const DOES_SAFE = 16;         // no spell does anything to it now
const DOES_CARRIED = 32;
const DOES_FLY = 64;          // thrown
const DOES_HEAD = 128;        // a gnome with a Horklump's head
const HEAD_REACH = 1200.0;    // ... it aims at a player this near
const HITS_AT = 256;
const MOST_HITS = 20;
const END_AFTER = 5.0;        // together this long: a defeat is a new one, shown as in the game
const GONE_KEEP = 3.0;        // a dead enemy's place still counts this long (CoopExtShots)

var CoopManager Mgr;
var CoopKeep Kept;
var CoopExtMatch Match;
var CoopExtSpawns Spawns;
var LevelInfo ForLevel;

var string FName[128];
var name FEvent[128];         // what its defeat sets off
var byte bThrown[128];        // may be thrown out, into a Despawner
var byte bMine[128];          // we run it (the host's decision)
var byte OwnSent[128];        // host: owner last sent (1 us, 2 partner), 0 none
var float OwnSentAt[128];
var byte bGone[128];          // died (here or at the partner's)
var byte bGoneSent[128];
var byte bNamed[128];         // guest: the host has given it to us before
var byte bToGo[128];          // defeated by the partner: Tick takes it away (never while paused)
var vector SentLoc[128];
var int SentYaw[128], SentHealth[128];
var float SentAt[128];
var name SentAnim[128];
var name CopyState[128];      // the game's name for "no state" (class name)
var vector GoalLoc[128];      // where the partner's game has it
var byte bGoal[128];
var vector GoalSpeed[128];    // one that flies: how fast it goes there
var float GoalAt[128];
var vector LastLoc[128];
var float GoneAt[128];
var string KnownAnims[255];   // animation names from the partner (bounded)
var float SpellsAt;            // looked at when for any player's spell in the air
var bool bSpells;
var int NumKnownAnims;
var int NumFoes;
var int FShots[128];          // what it can shoot: bits of CoopExtShots.Kind
var int FullHealth[128];
var int FDrops[128];          // the item it drops (CoopExtGoodies.Kind), -1: none
var float DropsLeft[128];     // how many the partner may still say it dropped (beans come back slowly)
var float DropAt[128];
var int DropsAll[128];        // beans the partner said it dropped on this map
const LEFT_BELOW = 150.0;     // so far below its lift it has been left behind
const DROPS_MAX = 300;
const BROUGHT_MAX = 24;
const BROUGHT_CLEAR = 200.0;  // never this near our player
var float MetAt;              // when the partner came (back)
var float BeatAt[128];        // when a boss was beaten here ...
var byte bBeat[128];          // a boss that is beaten: its scene goes on, no longer an enemy
var byte bLaughs[128];        // Peeves laughs, Aragog or the Basilisk is between two attacks
var float ShownAt[6];         // sounds, shakes and beans in hand: see MayShow
var float NeckGoal;           // Basilisk, first fight: the frame of its body is where it looks
var string FFrom[128];        // the spawner it came from, "": placed on the map
var byte bTold[128];          // host: the guest knows this spider
var float NamedAt[128];       // guest: the host's last word about it
var float TurnAt[128];        // host: this boss goes for the other player then
var float HitsLeft[128], HitsAt[128];
var float CaughtAt;           // a guard caught the partner
var name CaughtBy;            // the guard who has our player
var bool bEndFight;           // our boss fight is over: as soon as no cutscene runs
var byte bRan[128];           // bMine at the last look, and when it changed
var float SwitchAt[128];
var float FHeight[128];
var bool bShooters;           // one of them shoots at all
var float ScanAt, ListAt;
var bool bPartnerHere;
var byte bShared[128];        // host: has had its turn in that
var byte bNextTheirs;
var float BackAt[128];        // host: taken back from the guest, it was somewhere else there
var float Tokens, TokensAt;
var int SendFrom;             // with more to say than one scan sends: the next one starts here
var float AskedAt;
var string Wanted[16];        // guest: the enemies it asked for last
var int WantedNo;
var CoopExtLimbs Limbs;       // plants made of several figures
var int Does[128];            // a copy: what the partner's game says it is doing
var int SentDoes[128];
var int FLift[128];           // the lift that carries it (CoopExtWorld), while that still has to go; -1: none
var vector LiftAt[128];       // ... where on it
var float GrabAt[128];        // guest: when we picked it up
var int NumBrought;           // guest: of these came on this map

function Init(CoopManager m, CoopExtMatch ma)
{
    Mgr = m;
    Match = ma;
    Limbs = new class'CoopExtLimbs';
    Limbs.Mgr = m;
    LevelReset();
}

function LevelReset()
{
    ForLevel = None;
    Limbs.LevelReset();
    NumFoes = 0;
    bShooters = false;
    ScanAt = 0;
    ListAt = 0;
    bPartnerHere = false;
    bEndFight = false;
    MetAt = 0;
    CaughtAt = -100;
    CaughtBy = '';
    SendFrom = 0;
    AskedAt = 0;
    for (WantedNo = 0; WantedNo < ArrayCount(Wanted); WantedNo++)
        Wanted[WantedNo] = "";
    WantedNo = 0;
    NumBrought = 0;
}

static function bool IsFoe(Actor a)
{
    // (the ants' march of small spiders: CoopExtCrowd)
    if (a.IsA('SpiderDead'))
        return false;
    return a.IsA('firecrab') || a.IsA('CornishPixie') || a.IsA('GNOME') || a.IsA('Spider')
        || a.IsA('orangesnail') || a.IsA('Bowtruckle') || a.IsA('Horklumps') || a.IsA('Imp')
        || a.IsA('SpikyPlant') || a.IsA('Tentacula') || a.IsA('BossRailMove')
        || a.IsA('Aragog') || a.IsA('Basilisk') || IsGuard(a);
}

static function bool IsGuard(Actor a)
{
    return HChar(a) != None && HChar(a).bCouldWatchForHarry;
}

static function bool IsBoss(HChar p)
{
    return BossRailMove(p) != None || Aragog(p) != None || Basilisk(p) != None;
}

// A cutscene (or a small talk) moves it.
static function bool InScene(HChar p)
{
    return p.CutNotifyActor != None && p.CutNotifyActor != p;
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
    if (DropsLeft[i] < 1 || DropsAll[i] >= DROPS_MAX)
        return false;
    DropsLeft[i] -= 1;
    DropsAll[i]++;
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
    if (a.IsA('BossRailMove'))
        return 128;
    if (a.IsA('Aragog'))
        return 256;
    if (a.IsA('Basilisk'))
        return 512;
    return 0;
}

function bool InBigScene()
{
    return CoopExtMain(Mgr.Ext).Cut.BigScene();
}

function bool Listed(Actor a)
{
    local int i;

    for (i = 0; i < NumFoes; i++)
        if (Kept.Foes[i] == a)
            return true;
    return false;
}

// New enemies (spawned during play) join the list.
function AddNew()
{
    local HChar c;
    local SpiderMarker sm;

    foreach Mgr.AllActors(class'HChar', c)
    {
        if (!IsFoe(c) || c.bDeleteMe)
            continue;
        // (fell out of the world: whether something of it stays there is
        // chance, in each game its own)
        if (c.Health < 0 && c.Region.ZoneNumber == 0)
        {
            c.Destroy();
            continue;
        }
        if (Listed(c))
            continue;
        if (HostSpawns() && SpawnerOf(c) != "")
            c.Destroy();
        else
        {
            Spawns.NameNew(c);
            AddFoe(c, class'CoopExtSpawns'.static.IdOf(c));
        }
    }
    if (HostSpawns())
        foreach Mgr.AllActors(class'SpiderMarker', sm)
            sm.checkTime = sm.checkSpiderTime;
}

// True in the guest's game while the host's spawners count for both.
function bool HostSpawns()
{
    return !Mgr.bIsHost && bPartnerHere;
}

static function string SpawnerOf(HChar c)
{
    if (Spider(c) != None && (SpiderSpawner(c.Owner) != None || AragogAttendentSpawner(c.Owner) != None))
        return string(c.Owner.Name);
    return "";
}

// (Aragog's attendants are thrown up out of the pit)
static function bool DiesInHoles(HChar c)
{
    return c.default.bDespawnable && SpiderAttendent(c) == None;
}

static function class<Spider> SpiderKind(int k)
{
    switch (k)
    {
        case 0: return class'SpiderSmall';
        case 1: return class'SpiderLarge';
        case 2: return class'SpiderAttendent';
    }
    return None;
}

// Tells the guest of a spider our spawner made.
function SendSpider(int i)
{
    local Spider s;
    local int k;

    s = Spider(Kept.Foes[i]);
    while (SpiderKind(k) != None && SpiderKind(k) != s.Class)
        k++;
    bTold[i] = 1;
    if (SpiderKind(k) == None)
        return;
    Mgr.SendPeer("ES|"$k$"|"$FName[i]$"|"$FFrom[i]$"|"$int(s.Location.X)$"|"$int(s.Location.Y)$"|"$int(s.Location.Z)
        $"|"$(s.Rotation.Yaw & 65535)$"|"$s.DrawScale$"|"$s.attackSpeed$"|"$s.NormalSpeed$"|"$s.jumpingDistanceFromHarry
        $"|"$s.numSpellsDefault$"|"$s.fDamageAmount$"|"$int(s.canWander)$"|"$int(s.ePreAttackAnim == ATTACK_JUMP)$"|"$s.leaveDeadSpider);
}

// The host's spider, made at our own copy of its spawner.
function PeerSpider(out string parts[24], int n)
{
    local HiddenHPawn h, from;
    local class<Spider> c;
    local Spider s;
    local vector L;
    local rotator R;
    local int i, each, all;

    if (n < 19 || Mgr.bIsHost || InBigScene() || Len(parts[4]) > 32 || !class'CoopManager'.static.SafeMapName(parts[4])
        || FreeEntry() < 0)
        return;
    // (beaten here while we heard nothing of the host, whose one lives)
    i = FindFoe(parts[4]);
    if (i >= 0 && (bGone[i] == 0 || bToGo[i] != 0 || Mgr.Level.TimeSeconds - GoneAt[i] < ASK_AGAIN))
        return;
    c = SpiderKind(int(parts[3]));
    if (c == None)
        return;
    for (i = 0; i < NumFoes; i++)
        if (Alive(i) && FFrom[i] != "")
        {
            all++;
            each += int(FFrom[i] == parts[5]);
        }
    if (each >= SPIDERS_EACH || all >= SPIDERS_ALL)
        return;
    foreach Mgr.AllActors(class'HiddenHPawn', h)
        if (string(h.Name) == parts[5] && (SpiderSpawner(h) != None || AragogAttendentSpawner(h) != None))
        {
            from = h;
            break;
        }
    if (from == None)
        return;
    L.X = class'CoopManager'.static.PeerFloat(parts[6], 1000000);
    L.Y = class'CoopManager'.static.PeerFloat(parts[7], 1000000);
    L.Z = class'CoopManager'.static.PeerFloat(parts[8], 1000000);
    R.Yaw = int(parts[9]) & 65535;
    // (never on top of our player)
    if (VSize(L - Mgr.Player.Location) < BROUGHT_CLEAR)
        L = from.Location;
    s = Mgr.Spawn(c, from,, L, R);
    if (s == None)
        s = Mgr.Spawn(c, from,, from.Location, R);
    if (s == None)
        return;
    s.DrawScale = FClamp(class'CoopManager'.static.PeerFloat(parts[10], 10), 0.1, 5.0);
    s.attackSpeed = FClamp(class'CoopManager'.static.PeerFloat(parts[11], 1000), 10, 1000);
    s.NormalSpeed = FClamp(class'CoopManager'.static.PeerFloat(parts[12], 1000), 10, 1000);
    s.GroundSpeed = s.NormalSpeed;
    s.jumpingDistanceFromHarry = FClamp(class'CoopManager'.static.PeerFloat(parts[13], 2000), 0, 2000);
    s.numSpellsDefault = Clamp(int(parts[14]), 1, 10);
    s.numSpells = s.numSpellsDefault;
    s.fDamageAmount = FClamp(class'CoopManager'.static.PeerFloat(parts[15], 50), 0, 50);
    s.canWander = parts[16] == "1";
    s.ePreAttackAnim = ATTACK_REAR;
    if (parts[17] == "1")
        s.ePreAttackAnim = ATTACK_JUMP;
    s.leaveDeadSpider = FClamp(class'CoopManager'.static.PeerFloat(parts[18], 1), 0, 1);
    s.bIgnoreZonePainDamage = SpiderAttendent(s) != None;
    s.bDespawnable = DiesInHoles(s);
    i = FindFoe(parts[4]);
    if (i >= 0)
        FName[i] = "";
    AddFoe(s, parts[4]);
}

// The host has an enemy that is not here (a scene ran, something stood in its
// place, or it was lost here): once more.
function AskFor(string foe)
{
    if (InBigScene() || Mgr.Level.TimeSeconds - AskedAt < ASK_EVERY || Len(foe) > 32
        || !class'CoopManager'.static.SafeMapName(foe))
        return;
    AskedAt = Mgr.Level.TimeSeconds;
    Wanted[WantedNo] = foe;
    WantedNo = (WantedNo + 1) % ArrayCount(Wanted);
    Mgr.SendPeer("EQ|"$foe$"|1");
}

// Guest: enemies the host does not name (one says so every OWNER_EVERY) may
// not be there: beaten before a save the host has loaded, come from a trap
// that worked here only. Nobody would ever run them.
function AskUnknown(float now)
{
    local int i, asked;

    for (i = 0; i < NumFoes; i++)
    {
        if (InBigScene())
            NamedAt[i] = now;
        if (now - NamedAt[i] < UNKNOWN_AFTER || !Alive(i) || asked >= ASK_BATCH || !Mgr.LinkHasRoom())
            continue;
        if (Kept.Foes[i].bHidden || InScene(Kept.Foes[i]) || IsBoss(Kept.Foes[i]) || IsGuard(Kept.Foes[i]))
            continue;
        NamedAt[i] = now - UNKNOWN_AFTER + ASK_AGAIN;
        Mgr.SendPeer("EQ|"$FName[i]$"|0");
        asked++;
    }
}

// Host: is this enemy there? The guest that misses it gets it.
function Answer(string foe, bool bMissing)
{
    local int i;

    if (InBigScene() || !Mgr.LinkHasRoom() || Len(foe) > 32 || !class'CoopManager'.static.SafeMapName(foe))
        return;
    i = FindFoe(foe);
    if (Alive(i))
    {
        if (!bMissing)
            Mgr.SendPeer("EL|"$foe$"|1");
        else if (FFrom[i] != "")
            bTold[i] = 0;
        else if (!Kept.Foes[i].bHidden && !InScene(Kept.Foes[i]))
            SendFoe(i);
    }
    else if (!bMissing && (i >= 0 || NumFoes < MAX_FOES))
        Mgr.SendPeer("EL|"$foe$"|0");
}

static function class<HChar> FoeKind(int k)
{
    switch (k)
    {
        case 0: return class'SpiderSmall';
        case 1: return class'SpiderLarge';
        case 2: return class'SpiderAttendent';
        case 3: return class'firecrabLarge';
        case 4: return class'firecrabSmall';
        case 5: return class'CornishPixie';
        case 6: return class'GNOME';
        case 7: return class'orangesnailsp1';
        case 8: return class'orangesnail';
        case 9: return class'Bowtruckle';
        case 10: return class'Horklumps';
        case 11: return class'Imp';
        case 12: return class'SpikyPlant';
        case 13: return class'Tentacula';
    }
    return None;
}

function SendFoe(int i)
{
    local HChar p;
    local int k;

    p = Kept.Foes[i];
    // (a kind only one map has: the one it was made from)
    while (FoeKind(k) != None && !ClassIsChildOf(p.Class, FoeKind(k)))
        k++;
    if (FoeKind(k) == None)
        return;
    OwnSent[i] = 0;
    Mgr.SendPeer("ER|"$k$"|"$FName[i]$"|"$int(p.Location.X)$"|"$int(p.Location.Y)$"|"$int(p.Location.Z)
        $"|"$(p.Rotation.Yaw & 65535)$"|"$p.DrawScale$"|"$FEvent[i]);
}

// Guest: an enemy of the host we have asked for.
function PeerFoe(out string parts[24], int n)
{
    local class<HChar> c;
    local HChar p;
    local name ev;
    local vector L;
    local rotator R;
    local int i, k;

    if (n < 11 || Mgr.bIsHost || InBigScene())
        return;
    for (k = 0; k < ArrayCount(Wanted); k++)
        if (Wanted[k] != "" && Wanted[k] == parts[4])
            break;
    c = FoeKind(int(parts[3]));
    i = FindFoe(parts[4]);
    if (k == ArrayCount(Wanted) || c == None || Alive(i) || FreeEntry() < 0 || NumBrought >= BROUGHT_MAX)
        return;
    Wanted[k] = "";
    L.X = class'CoopManager'.static.PeerFloat(parts[5], 1000000);
    L.Y = class'CoopManager'.static.PeerFloat(parts[6], 1000000);
    L.Z = class'CoopManager'.static.PeerFloat(parts[7], 1000000);
    R.Yaw = int(parts[8]) & 65535;
    if (VSize(L - Mgr.Player.Location) < BROUGHT_CLEAR)
        return;                // (we ask again)
    p = Mgr.Spawn(c, , , L, R);
    if (p == None)
        return;
    NumBrought++;
    p.DrawScale = FClamp(class'CoopManager'.static.PeerFloat(parts[9], 10), 0.1, 5.0);
    class'CoopExtSpawns'.static.SetMark(p, "CoopF_"$parts[4]);
    // (only what the defeat of one of this map's enemies sets off; its own if
    // we know it)
    for (k = 0; k < NumFoes; k++)
        if (FEvent[k] != '' && string(FEvent[k]) == parts[10] && (i < 0 || k == i))
            ev = FEvent[k];
    p.Event = ev;
    p.bDespawnable = DiesInHoles(p);
    if (i >= 0)
        FName[i] = "";
    AddFoe(p, parts[4]);
    Mgr.LogMsg("enemy "$parts[4]$" was missing here: again as in "$Mgr.RemoteName$"'s game");
}

// Not in the host's game: out of ours without a word to the partner.
function TakeAway(int i)
{
    Mgr.LogMsg("enemy "$FName[i]$" is not in "$Mgr.RemoteName$"'s game: away");
    FName[i] = "";
    bGone[i] = 1;
    bToGo[i] = 1;
    GoneAt[i] = Mgr.Level.TimeSeconds;
}

// A new entry, or the one of a dead spider that came from a spawner.
function int FreeEntry()
{
    local int i;

    if (NumFoes < MAX_FOES)
        return NumFoes;
    for (i = 0; i < NumFoes; i++)
        if (bGone[i] != 0 && bToGo[i] == 0 && FFrom[i] != "" && Mgr.Level.TimeSeconds - GoneAt[i] > REUSE_AFTER)
            return i;
    return -1;
}

function AddFoe(HChar c, string id)
{
    local int e;

    e = FreeEntry();
    if (e < 0)
        return;
    Kept.Foes[e] = c;
    Limbs.Forget(e);
    FName[e] = id;
    FEvent[e] = c.Event;
    bThrown[e] = byte(c.bDespawnable || c.IsA('GNOME') || c.IsA('Imp') || c.IsA('CornishPixie') || c.IsA('Bowtruckle'));
    // until the host says otherwise, the host runs it
    bMine[e] = byte(Mgr.bIsHost);
    OwnSent[e] = 0;
    bShared[e] = 0;
    BackAt[e] = -100;
    bGone[e] = 0;
    bGoneSent[e] = 0;
    bNamed[e] = 0;
    bToGo[e] = 0;
    Kept.FoeAsleep[e] = 0;
    bGoal[e] = 0;
    LastLoc[e] = c.Location;
    SentAt[e] = -100;
    FShots[e] = ShotsOf(c);
    FHeight[e] = c.CollisionHeight;
    FDrops[e] = -1;
    DropsAll[e] = 0;
    DropAt[e] = Mgr.Level.TimeSeconds;
    SwitchAt[e] = -100;
    bRan[e] = bMine[e];
    if (c.IsA('GNOME'))
    {
        FDrops[e] = 0;
        DropsLeft[e] = 60;
    }
    else if (c.IsA('Bowtruckle'))
    {
        FDrops[e] = 8;
        DropsLeft[e] = 1;
    }
    bShooters = bShooters || FShots[e] != 0;
    FullHealth[e] = Max(1, Max(c.Health, c.default.Health));
    FFrom[e] = SpawnerOf(c);
    bTold[e] = 0;
    GoneAt[e] = 0;
    NamedAt[e] = Mgr.Level.TimeSeconds;
    bBeat[e] = 0;
    BeatAt[e] = 0;
    bLaughs[e] = 0;
    TurnAt[e] = 0;
    HitsLeft[e] = BOSS_HITS_SPARE;
    Does[e] = 0;
    SentDoes[e] = -1;
    GrabAt[e] = -100;
    FLift[e] = CoopExtMain(Mgr.Ext).World.LiftOf(c);
    if (FLift[e] >= 0)
        LiftAt[e] = c.Location - Kept.MoverAt(FLift[e]).Location;
    Kept.NoteSpell(e, c);
    HitsAt[e] = Mgr.Level.TimeSeconds;
    NumFoes = Max(NumFoes, e + 1);
}

// Host: a gnome the guest runs is there, and gnomes eat Horklumps, whoever runs
// those.
function bool Eaten(HChar p)
{
    local int i;

    if (Horklumps(p) == None)
        return false;
    for (i = 0; i < NumFoes; i++)
        if (RanHere(i, false) && Alive(i) && GNOME(Kept.Foes[i]) != None && VSize(Kept.Foes[i].Location - p.Location) < EAT_REACH)
            return true;
    return false;
}

// Our player has it in the hand, or is just bending down for it.
function bool Carries(Actor a)
{
    return Mgr.Player.CarryingActor == a || (Mgr.Player.ActorToCarry == a && Mgr.Player.IsInState('statePickupItem'));
}

function LetGo(Actor a)
{
    if (Mgr.Player.CarryingActor == a)
        Mgr.Player.DropCarryingActor();
    else if (Mgr.Player.ActorToCarry == a)
        Mgr.Player.ActorToCarry = None;
}

// What an enemy we run is doing (DOES_...); a boss: BossFlags.
function int DoesOf(int i)
{
    local HChar p;
    local GNOME g;
    local int f, hits;

    p = Kept.Foes[i];
    if (IsBoss(p))
        return BossFlags(p);
    if (Kept.FoeAsleep[i] != 0)
        return Does[i];
    g = GNOME(p);
    if (g != None || Imp(p) != None)
    {
        if (g != None && JellybeanLowRes(g.aHolding) != None)
            f += DOES_BEAN;
        if (g != None && HorklumpsHead(g.aHolding) != None)
            f += DOES_HEAD;
        if (p.bObjectCanBePickedUp)
            f += DOES_LIE;
        if (p.Owner == Mgr.Player)
            f += DOES_CARRIED;
        else if (p.IsInState('stateBeingThrown'))
            f += DOES_FLY;
        else if (p.IsInState('stateDied'))
            f += DOES_STAY;
    }
    if (Imp(p) != None)
        hits = Imp(p).numAttacks;
    else if (CornishPixie(p) != None)
    {
        hits = CornishPixie(p).numAttacks;
        if (CornishPixie(p).bStunned)
            f += DOES_STAY;     // (it falls and bursts where it was beaten)
    }
    else if (Spider(p) != None)
    {
        hits = Spider(p).numSpells;
        if (Kept.LiesDead(p))
            f += DOES_STAY;
    }
    else if (firecrab(p) != None)
    {
        hits = firecrab(p).iNumSpellHitsToFlip;
        if (Kept.IsFlipped(p))
            f += DOES_BACK;
        if (p.IsInState('stayFlipped') || p.IsInState('FallOverLedge'))
            f += DOES_STAY;
    }
    else if (orangesnail(p) != None && Kept.IsFlipped(p))
        f += DOES_BACK;         // stunned: it can be pushed
    if (Kept.IsSafe(p) && Kept.HasSpell(i))
        f += DOES_SAFE;
    return f + HITS_AT * Clamp(hits, 0, MOST_HITS);
}

// It stays with who runs it: it lies on its back or somebody has it.
// (A gnome that is about to throw a head at the player there, too.)
function bool Stays(int i)
{
    local int f;
    local vector L;

    if (IsBoss(Kept.Foes[i]))
        return false;
    f = DoesOf(i);
    if ((f & (DOES_LIE + DOES_BACK + DOES_STAY + DOES_CARRIED + DOES_FLY)) != 0)
        return true;
    if ((f & DOES_HEAD) == 0)
        return false;
    L = Mgr.RLoc;
    if (bMine[i] != 0)
        L = Mgr.Player.Location;
    return VSize(L - Kept.Foes[i].Location) < HEAD_REACH;
}

// What of DOES_... there is for its kind (DoesOf); the partner's word counts
// for nothing else.
static function int CanDo(HChar p)
{
    local int f;

    f = 0x7FFFFF00 + DOES_SAFE;
    if (GNOME(p) != None)
        return f + DOES_BEAN + DOES_HEAD + DOES_LIE + DOES_CARRIED + DOES_FLY + DOES_STAY;
    if (Imp(p) != None)
        return f + DOES_LIE + DOES_CARRIED + DOES_FLY + DOES_STAY;
    if (firecrab(p) != None)
        return f + DOES_BACK + DOES_STAY;
    if (CornishPixie(p) != None || Spider(p) != None)
        return f + DOES_STAY;
    if (orangesnail(p) != None)
        return f + DOES_BACK;
    return f;
}

// Our copy is as the partner's game says: what works on it, whether we can
// pick it up, the hits it still takes, and how it goes on when we run it.
function TakeDoes(int i, int f)
{
    local HChar p;
    local GNOME g;
    local int hits;
    local bool bDead;

    p = Kept.Foes[i];
    bDead = Kept.LiesDead(p);
    f = Clamp(f, 0, HITS_AT * (MOST_HITS + 1) - 1) & CanDo(p);
    if ((Does[i] & DOES_CARRIED) != 0 && (f & DOES_CARRIED) == 0)
        OutOfHand(p);
    hits = f / HITS_AT;
    g = GNOME(p);
    if (g != None || Imp(p) != None)
    {
        p.bObjectCanBePickedUp = (f & DOES_LIE) != 0;
        if ((f & (DOES_LIE + DOES_CARRIED + DOES_FLY)) != 0)
            Kept.FoePhys[i] = 2;        // (it lands, then it lies or walks)
        else if ((Does[i] & (DOES_LIE + DOES_CARRIED + DOES_FLY)) != 0)
            Kept.FoePhys[i] = 1;
        if (g != None && p.bObjectCanBePickedUp)
        {
            // (it has dropped them in the partner's game)
            g.iBeans = 0;
            g.iPotions = 0;
        }
    }
    if (Imp(p) != None)
        Imp(p).numAttacks = hits;
    else if (CornishPixie(p) != None)
    {
        CornishPixie(p).numAttacks = hits;
        CornishPixie(p).bStunned = (f & DOES_STAY) != 0;
    }
    else if (Spider(p) != None)
    {
        Spider(p).numSpells = hits;
        if (SpiderLarge(p) != None && hits <= 0 && (f & DOES_STAY) != 0 && p.bCollideActors)
            Kept.LayDown(p);
    }
    else if (firecrab(p) != None)
        firecrab(p).iNumSpellHitsToFlip = hits;
    else if (orangesnail(p) != None)
    {
        if ((f & DOES_BACK) != 0 && orangesnail(p).bLeaveTrail)
            DryTrail(orangesnail(p));
        orangesnail(p).bLeaveTrail = (f & DOES_BACK) == 0;
    }
    if (Kept.HasSpell(i))
        Kept.SetSpell(i, (f & DOES_SAFE) != 0, (f & DOES_BACK) != 0);
    Does[i] = f;
    Kept.FoeState[i] = GoesOn(p, f, Kept.FoeState[i]);
    // (we beat it while we heard nothing of the partner, whose one counts)
    if (bDead && !Kept.LiesDead(p))
    {
        OutOfHand(p);
        Freeze(i);
        Kept.FoeState[i] = 'Wander';
    }
}

// The state it goes on with when we run it from now on. was: when it became a
// copy; not once more what began with a hit then.
static function name GoesOn(HChar p, int f, name was)
{
    if (class'CoopKeep'.static.LiesDead(p))
        return '';
    if (firecrab(p) != None)
    {
        if ((f & DOES_STAY) != 0 || ((f & DOES_BACK) != 0 && firecrabSmall(p) == None))
            return 'stayFlipped';
        if ((f & DOES_BACK) != 0)
            return 'DoFlip';
        if (was == 'stayFlipped' || was == 'DoFlip' || was == 'stateHitBySpell' || was == 'FallOverLedge')
            return 'patrol';
    }
    else if (CornishPixie(p) != None)
    {
        if ((f & DOES_STAY) != 0)
            return 'stateDying';
        if (was == 'stateDying' || was == 'HitGround' || was == 'BlowUpAndDie')
            return 'stateLoopSplinePath';
    }
    else if (orangesnail(p) != None)
    {
        if ((f & DOES_BACK) != 0)
            return 'Stunned';
        if (was == 'Stunned' || was == 'Pushed' || was == 'RecoverFromPush')
            return 'patrol';
    }
    else if (Imp(p) != None)
    {
        if ((f & (DOES_LIE + DOES_CARRIED + DOES_FLY)) != 0)
            return 'HitGroundWhenThrown';
        if (was == 'stateHitByFlipendo' || was == 'HitGroundWhenThrown' || was == 'stateBeingThrown' || was == 'stateBeingCarried'
            || was == 'stateGetAwayFromHarry' || was == 'stateGotAwayFromHarry' || was == 'stateUpFromStunned')
            return 'stateRunAway';
    }
    else if (GNOME(p) != None)
    {
        if ((f & (DOES_LIE + DOES_CARRIED + DOES_FLY)) != 0)
            return 'stateGettingUp';
        if (was == 'stateHitByFlip' || was == 'stateGettingUp' || was == 'stateBeingThrown' || was == 'stateWasHoldingByHarry'
            || was == 'stateThrowMushroomLump')
            return 'stateRunAway';
    }
    return was;
}

// How the game itself lets an enemy end: what falls, bursts or crumbles.
static function ShowEnd(HChar p)
{
    local CoopEndFx fx;

    if (Bowtruckle(p) != None)
    {
        Bowtruckle(p).PlaySoundOuch();
        p.Spawn(Bowtruckle(p).Particles.Hit, , , p.Location, rot(0,0,0));
        p.Spawn(Bowtruckle(p).Particles.Died, , , p.Location, rot(0,0,0));
    }
    else if (GNOME(p) != None || Imp(p) != None)
    {
        if (GNOME(p) != None)
            GNOME(p).PlaySoundCrash();
        else
            p.PlaySound(Sound'horklump_mushroom_head_explode', SLOT_None, 0.8, , 70000.0, 1.0, , false);
        if (Rand(2) == 0)
            p.Spawn(class'DustCloud01_tiny', , , p.Location, p.Rotation);
        else
            p.Spawn(class'DustCloud02_small', , , p.Location, p.Rotation);
    }
    else if (CornishPixie(p) != None || SpiderLarge(p) != None)
    {
        fx = p.Spawn(class'CoopEndFx');
        if (fx == None)
            return;
        if (CornishPixie(p) != None)
        {
            p.PlaySound(Sound'horklump_mushroom_head_explode', SLOT_None, 0.8, , 70000.0, 1.0, , false);
            fx.Begin(class'PixieExplode', None);
        }
        else
            fx.Begin(class'WebFx', class'WebDust');
    }
}

// Stunned: its trail is gone at once (orangesnail.EndTrail).
static function DryTrail(orangesnail s)
{
    local int k;

    for (k = 0; k < ArrayCount(s.arrayTrail); k++)
        if (s.arrayTrail[k] != None)
            s.arrayTrail[k].StopUsing();
}

static function OutOfHand(HChar p)
{
    p.SetCollision(p.default.bCollideActors, p.default.bBlockActors, p.default.bBlockPlayers);
    p.bCollideWorld = p.default.bCollideWorld;
}

// Every frame: our player picks up a gnome or an imp the partner's game runs.
// From now on we run it; the host decides whether that holds.
function Grab()
{
    local int i;
    local Actor a;

    a = Mgr.Player.CarryingActor;
    if (a == None && Mgr.Player.IsInState('statePickupItem'))
        a = Mgr.Player.ActorToCarry;
    if (HChar(a) == None || !bPartnerHere)
        return;
    for (i = 0; i < NumFoes; i++)
        if (Kept.Foes[i] == a && bMine[i] == 0 && bGone[i] == 0)
        {
            bMine[i] = 1;
            Live(i);
            GrabAt[i] = Mgr.Level.TimeSeconds;
            OwnSent[i] = 0;
            if (!Mgr.bIsHost)
                Mgr.SendPeer("EC|"$FName[i]);
        }
}

// Host: the guest has picked it up.
function PeerGrabs(int i)
{
    local HChar p;

    p = Kept.Foes[i];
    if ((GNOME(p) != None || Imp(p) != None) && !InBigScene() && CoopExtMain(Mgr.Ext).World.GuestNear(p.Location, GRAB_REACH))
    {
        if (bMine[i] != 0 && p.bObjectCanBePickedUp && !Carries(p) && p.Owner != Mgr.Player)
            bMine[i] = 0;
        if (bMine[i] == 0)
        {
            OwnSent[i] = 0;
            return;
        }
    }
    Mgr.SendPeer("EO|"$FName[i]$"|0|"$DoesOf(i)$"|1");
}

// What one good hit takes from a boss.
static function float HitWorth(HChar p)
{
    if (Aragog(p) != None)
        return Aragog(p).damageVulnerable;
    if (Basilisk(p) != None)
        return class'spellSwordFire'.default.fFullDamage;
    return 1;
}

static function int HealthOf(HChar p)
{
    if (BossRailMove(p) != None)
        return BossRailMove(p).iNumHitsToBeat - BossRailMove(p).iNumHits;
    if (Aragog(p) != None)
        return int(Aragog(p).HealthAragog + 0.99);
    return p.Health;
}

// A boss is shared only while our own fight with it is on; before and after
// it stands in both games as the map has it (a cutscene moves it).
function bool Fights(HChar p)
{
    if (Mgr.InCutscene())
        return false;
    if (Aragog(p) != None)
        return Mgr.Player.BossTarget != None && Aragog(p).bPhaseOneOver && Aragog(p).HealthAragog > 0;
    // (not before it has set itself up for this fight)
    if (Basilisk(p) != None)
        return Mgr.Player.BossTarget == p && p.Health > 0 && !Basilisk(p).bBasilFinishedForGood
            && !p.IsInState('stateInitBasil1') && !p.IsInState('stateInitBasil2');
    return p.IsA('BossRailMove') && Mgr.Player.BossTarget == p;
}

// Aragog or the Basilisk between two attacks, as far as we know: here, or in the partner's game.
function bool Between(int i)
{
    if (bMine[i] == 0)
        return bLaughs[i] != 0;
    return IsBetween(Kept.Foes[i]);
}

static function bool IsBetween(HChar p)
{
    local Basilisk b;

    b = Basilisk(p);
    if (b == None)
        return p.IsInState('stateHarryHunting');
    if (!b.bDidFirstBattle)
        return b.IsInState('stateWait1');
    // (once at the next hole it has chosen its player)
    return b.IsInState('stateWait2') && !b._BasilSmoke.bEmit;
}

// Whose turn it is with a boss (host only).
function BossTurn(int i)
{
    local float now, late;

    now = Mgr.Level.TimeSeconds;
    late = BOSS_LATE;
    if (Basilisk(Kept.Foes[i]) != None)
        late *= 2;
    if (TurnAt[i] == 0)
        TurnAt[i] = now + BOSS_TURN;
    else if (now >= TurnAt[i] && (BossRailMove(Kept.Foes[i]) != None || Between(i) || now >= TurnAt[i] + late))
    {
        TurnAt[i] = now + BOSS_TURN;
        bMine[i] = 1 - bMine[i];
    }
}

// The hits the partner's game counted on its boss. The host takes no more
// than two players can land.
function BossHits(int i, int h)
{
    local BossRailMove b;
    local Aragog a;
    local Basilisk bas;
    local int hits;
    local float life;

    a = Aragog(Kept.Foes[i]);
    b = BossRailMove(Kept.Foes[i]);
    if (b != None)
        hits = b.iNumHitsToBeat - Clamp(h, 1, b.iNumHitsToBeat);
    HitsLeft[i] = FMin(BOSS_HITS_SPARE, HitsLeft[i] + (Mgr.Level.TimeSeconds - HitsAt[i]) / BOSS_HIT_EVERY);
    HitsAt[i] = Mgr.Level.TimeSeconds;
    bas = Basilisk(Kept.Foes[i]);
    if (bas != None)
    {
        life = Clamp(h, 1, 100);
        if (Mgr.bIsHost)
            life = FMax(life, bas.Health - HitsLeft[i] * HitWorth(bas));
        if (int(life) >= bas.Health)
            return;
        if (Mgr.bIsHost)
            HitsLeft[i] -= (bas.Health - life) / HitWorth(bas);
        bas.Health = life;
        // (the game's own rules: Basilisk.BasilHitBySpell)
        if (bas.bDidFirstBattle && bas.Health < 12)
            bas.bTookFirstDeathBlow = true;
        if (bas.bDidFirstBattle && !bas.bMidFightWarned && bas.GetHealth() <= 0.5)
        {
            bas.bMidFightWarned = true;
            if (bas.myTom != None)
                bas.myTom.PlayMidFightDialog();
        }
        return;
    }
    if (a != None)
    {
        life = Clamp(h, 1, 100);
        if (Mgr.bIsHost)
            life = FMax(life, a.HealthAragog - HitsLeft[i] * a.damageVulnerable);
        if (life >= a.HealthAragog)
            return;
        if (Mgr.bIsHost)
            HitsLeft[i] -= (a.HealthAragog - life) / a.damageVulnerable;
        a.HealthAragog = life;
        // (the game's own rule: Aragog.HandleSpellRictusempra)
        a.RearUpTime = a.RearUpTimeStart + (a.RearUpTimeEnd - a.RearUpTimeStart) * (1 - a.GetHealth());
        return;
    }
    if (hits <= b.iNumHits)
        return;
    if (Mgr.bIsHost)
    {
        hits = Min(hits, b.iNumHits + int(HitsLeft[i]));
        if (hits <= b.iNumHits)
            return;
        HitsLeft[i] -= hits - b.iNumHits;
    }
    b.iNumHits = hits;
    b.PlayOuchSfx(false);
    // (the game's own rule: every hit makes it faster)
    b.MoveSpeed = b.GroundSpeed + (b.GroundSpeedEnd - b.GroundSpeed) * b.iNumHits / b.iNumHitsToBeat;
    if (Mgr.Player.Difficulty == DifficultyMedium)
        b.MoveSpeed *= 1.3;
    else if (Mgr.Player.Difficulty == DifficultyHard)
        b.MoveSpeed *= 1.8;
}

// Beaten in the partner's game: what BossRailMove.TakeDamage does with the
// last hit. The scene that follows may already run here: then the camera
// and the player are its until it ends.
function BossBeaten(int i)
{
    local BossRailMove b;
    local bool bScene;

    Mgr.LogMsg("boss "$FName[i]$" beaten in "$Mgr.RemoteName$"'s game");
    if (Aragog(Kept.Foes[i]) != None)
    {
        // (its own last state ends the fight and starts the scene)
        Live(i);
        bBeat[i] = 1;
        Aragog(Kept.Foes[i]).HealthAragog = 0;
        Kept.Foes[i].eVulnerableToSpell = SPELL_None;
        Kept.Foes[i].GotoState('stateBeatAragog');
        return;
    }
    if (Basilisk(Kept.Foes[i]) != None)
    {
        if (Mgr.Player.BossTarget != Kept.Foes[i])
            return;
        Live(i);
        bBeat[i] = 1;
        Kept.Foes[i].Health = 0;
        Basilisk(Kept.Foes[i]).BeatBoss();
        return;
    }
    b = BossRailMove(Kept.Foes[i]);
    bScene = Mgr.InCutscene();
    if (Kept.FoeAsleep[i] != 0)
        Kept.FoeState[i] = 'stateIdle';
    Live(i);
    bBeat[i] = 1;
    b.iNumHits = b.iNumHitsToBeat;
    b.PlayOuchSfx(false);
    b.SendDefeatedTrigger();
    b.CleanupAfterBoss();
    bEndFight = true;
    if (!bScene)
    {
        EndFight();
        b.SetPhysics(PHYS_Flying);
        b.GroundSpeed = 300.0;
        b.GotoState('stateIdle');
    }
}

function EndFight()
{
    bEndFight = false;
    if (BossRailMove(Mgr.Player.BossTarget) != None)
        Mgr.Player.StopBossEncounter();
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
    local int i, k, f, first, sent;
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
        ListAt = now + 0.5;
        AddNew();
        if (HostSpawns())
            AskUnknown(now);
    }
    for (i = 0; i < NumFoes; i++)
        if (bToGo[i] != 0)
        {
            k = bToGo[i];
            bToGo[i] = 0;
            if (Kept.Foes[i] != None && !Kept.Foes[i].bDeleteMe)
            {
                if (SpikyPlant(Kept.Foes[i]) != None)
                    class'CoopExtLimbs'.static.Wither(SpikyPlant(Kept.Foes[i]));
                else if (Tentacula(Kept.Foes[i]) != None)
                    class'CoopExtLimbs'.static.TakeAway(Tentacula(Kept.Foes[i]));
                if (k == 2 && !Kept.Foes[i].bHidden)
                    ShowEnd(Kept.Foes[i]);
                Kept.Foes[i].Destroy();
            }
        }
    if (bEndFight && !Mgr.InCutscene())
        EndFight();
    // (at once: a copy a scene has taken could not turn or walk, and the scene
    // would wait for it for ever)
    for (i = 0; i < NumFoes; i++)
        if (Kept.FoeAsleep[i] != 0 && Kept.Foes[i] != None && (InScene(Kept.Foes[i]) || (IsBoss(Kept.Foes[i]) && !Fights(Kept.Foes[i]))))
            Live(i);
    for (i = 0; i < NumFoes; i++)
        if (Aragog(Kept.Foes[i]) != None)
            AragogFalls(Aragog(Kept.Foes[i]));
        else if (Kept.Foes[i] != None && IsGuard(Kept.Foes[i]))
            WatchGuard(Kept.Foes[i]);
    Grab();
    MoveCopies(dt);
    if (now < ScanAt)
        return;
    ScanAt = now + SEND_EVERY;
    here = PartnerHere() && CoopExtMain(Mgr.Ext).Session.SameWorld();
    if (here && !bPartnerHere)
        MetAt = now;
    if (here && !bPartnerHere)
        for (i = 0; i < NumFoes; i++)
        {
            // (the word of it may have got lost in the break)
            if (bBeat[i] != 0 && BeatAt[i] > 0 && now - BeatAt[i] < BEAT_AGAIN)
                Mgr.SendPeer("EB|"$FName[i]);
            bGoneSent[i] = 0;   // the partner gets the dead ones again
            OwnSent[i] = 0;     // ... and who runs which
            bShared[i] = 0;
            bTold[i] = 0;
            Limbs.Meet(i);
            NamedAt[i] = now;
            if (!Mgr.bIsHost && bGone[i] == 0 && FFrom[i] != "" && Kept.Foes[i] != None && string(Kept.Foes[i].Name) == FName[i])
                TakeAway(i);    // from our own spawner, while we were alone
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
        if (bGone[i] == 0 && Alive(i) && Tentacula(Kept.Foes[i]) != None)
            Limbs.Run(i, FName[i], Tentacula(Kept.Foes[i]), bMine[i] != 0, here);
        else if (bGone[i] == 0 && Alive(i) && SpikyPlant(Kept.Foes[i]) != None)
            Limbs.RunSpiky(i, FName[i], SpikyPlant(Kept.Foes[i]), bMine[i] != 0, Kept.FoeAsleep[i] != 0, here);
    // (each gets its turn, however many there are)
    first = SendFrom;
    for (k = 0; k < NumFoes; k++)
    {
        i = (first + k) % NumFoes;
        if (sent < SEND_BATCH)
            SendFrom = (i + 1) % NumFoes;
        if (bRan[i] != bMine[i])
        {
            bRan[i] = bMine[i];
            SwitchAt[i] = now;
        }
        p = Kept.Foes[i];
        // (a Bowtruckle that falls apart is only hidden until its cry has ended)
        if (bGone[i] == 0 && (p == None || p.bDeleteMe || (bMine[i] != 0 && Bowtruckle(p) != None && p.IsInState('stateHitBySpell'))))
        {
            bGone[i] = 1;
            GoneAt[i] = now;
        }
        if (bGone[i] != 0)
        {
            if (here && bGoneSent[i] == 0 && FName[i] != "" && sent < SEND_BATCH && Mgr.LinkHasRoom())
            {
                bGoneSent[i] = 1;
                Mgr.SendPeer("ED|"$FName[i]);
                sent++;
            }
            continue;
        }
        if (IsBoss(p))
        {
            if (bBeat[i] != 0 && Basilisk(p) != None && Fights(p))
                bBeat[i] = 0;       // its second fight
            if (bBeat[i] == 0 && HealthOf(p) <= 0)
            {
                bBeat[i] = 1;
                if (bMine[i] != 0)
                    BeatAt[i] = now;
                if (here && bMine[i] != 0)
                    Mgr.SendPeer("EB|"$FName[i]);
            }
            if (bBeat[i] != 0 || !Fights(p))
                continue;
        }
        if (!here || (p.bHidden && Basilisk(p) == None) || InBigScene() || InScene(p))
            continue;
        LastLoc[i] = p.Location;
        // (a copy would fall off its lift: both games bring it up)
        if (FLift[i] >= 0 && !OffLift(i, p))
            continue;
        if (Mgr.bIsHost && Mgr.RecvCount > 0)
        {
            // the host decides: the nearer player who is not unconscious
            dMe = VSize(p.Location - Mgr.Player.Location);
            dPa = VSize(p.Location - Mgr.RLoc);
            // (all for one player: shared anew once that is over)
            if ((Mgr.bRemoteDowned && !Mgr.bDowned) || !CoopExtMain(Mgr.Ext).Session.PlaceCounts()
                || (now - BackAt[i] < BACK_FOR && !Mgr.bDowned))
            {
                bMine[i] = 1;
                bShared[i] = 0;
            }
            else if (Mgr.bDowned && !Mgr.bRemoteDowned)
            {
                bMine[i] = 0;
                bShared[i] = 0;
            }
            else if (IsBoss(p))
                BossTurn(i);
            else if (p.IsInState('CaughtHarry'))
                bMine[i] = 1;
            else if (Stays(i))
            {
                // (nobody else gets it now)
            }
            else if (bShared[i] == 0 && dMe < SHARE_REACH && !IsGuard(p) && Abs(dMe - dPa) < OWN_MARGIN
                && VSize(Mgr.RLoc - Mgr.Player.Location) < TOGETHER && !Aimed(p))
            {
                bShared[i] = 1;
                bMine[i] = 1 - bNextTheirs;
                bNextTheirs = 1 - bNextTheirs;
            }
            else if (bMine[i] != 0 && dMe > dPa + OWN_MARGIN && !Aimed(p))
                bMine[i] = 0;
            else if (bMine[i] == 0 && dPa > dMe + OWN_MARGIN && !Aimed(p))
                bMine[i] = 1;
            if (FFrom[i] != "" && bTold[i] == 0)
            {
                if (sent >= SEND_BATCH || !Mgr.LinkHasRoom())
                    continue;
                SendSpider(i);
                sent++;
            }
            if (sent < SEND_BATCH && Mgr.LinkHasRoom() && (OwnSent[i] != 2 - bMine[i] || now - OwnSentAt[i] >= OWNER_EVERY))
            {
                OwnSent[i] = 2 - bMine[i];
                OwnSentAt[i] = now;
                Mgr.SendPeer("EO|"$FName[i]$"|"$(1 - bMine[i])$"|"$DoesOf(i));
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
        f = DoesOf(i);
        if (f == SentDoes[i] && VSize(p.Location - SentLoc[i]) < 10.0 && YawDiff(p.Rotation.Yaw, SentYaw[i]) < 1000
            && HealthOf(p) == SentHealth[i] && p.AnimSequence == SentAnim[i] && now - SentAt[i] < KEEPALIVE && Basilisk(p) == None)
            continue;
        SentLoc[i] = p.Location;
        SentYaw[i] = p.Rotation.Yaw & 65535;
        SentHealth[i] = HealthOf(p);
        SentAnim[i] = p.AnimSequence;
        SentAt[i] = now;
        SentDoes[i] = f;
        Mgr.SendPeer("EN|"$FName[i]$"|"$int(p.Location.X)$"|"$int(p.Location.Y)$"|"$int(p.Location.Z)
            $"|"$SentYaw[i]$"|"$SentHealth[i]$"|"$p.AnimSequence$"|"$p.AnimRate$"|"$p.AnimFrame$"|"$int(p.bAnimLoop)
            $"|"$(p.Rotation.Pitch & 65535)$"|"$f$NeckText(Basilisk(p)));
        sent++;
    }
}

// True: its lift is up. The host puts up what the lift has left below.
function bool OffLift(int i, HChar p)
{
    local vector up;

    if (!CoopExtMain(Mgr.Ext).World.LiftIsUp(FLift[i]))
        return false;
    up = LiftAt[i];
    if (Kept.MoverAt(FLift[i]) != None)
        up += Kept.MoverAt(FLift[i]).Location;
    if (Mgr.bIsHost && up.Z - p.Location.Z > LEFT_BELOW)
        Mgr.LogMsg("enemy "$FName[i]$" missed its lift, put up: "$p.SetLocation(up));
    FLift[i] = -1;
    return true;
}

// Of a boss. 1: laughs or between two attacks; the Basilisk also 2: out of sight, 4: at
// a hole (it smokes), 8: second fight.
static function int BossFlags(HChar p)
{
    local Basilisk b;
    local int f;

    b = Basilisk(p);
    if (b == None)
        return int(p.IsInState('ShortWait') || p.IsInState('stateHarryHunting'));
    f = int(IsBetween(b)) + 2 * int(b.bHidden) + 8 * int(b.bDidFirstBattle);
    if (b._BasilSmoke != None && b._BasilSmoke.bEmit)
        f += 4;
    return f;
}

// What the Basilisk's neck plays, apart from the body.
static function string NeckText(Basilisk b)
{
    if (b == None || b._AnimChannel == None)
        return "";
    return "|"$b._AnimChannel.AnimSequence$"|"$b._AnimChannel.AnimRate$"|"$b._AnimChannel.AnimFrame$"|"$int(b._AnimChannel.bAnimLoop);
}

// The copy of the Basilisk: out of sight or not, its hole, its neck.
function ShowBasil(Basilisk b, int f, out string parts[24], int n)
{
    local name A;
    local int k, best, shake;

    if (b._BasilSmoke != None && b._BasilSmoke.bEmit != ((f & 4) != 0))
    {
        b._BasilSmoke.bEmit = (f & 4) != 0;
        if (b._BasilSmoke.bEmit)
        {
            for (k = 1; k < b.NumHoles; k++)
                if (VSize(b.HoleMarker[k].Location - b.Location) < VSize(b.HoleMarker[best].Location - b.Location))
                    best = k;
            b.CurrentHole = best;
            b.aLastHole = b.HoleMarker[best];
            b._BlockPlayer.SetLocation2(b.aLastHole.Location + vect(0,0,100));
            b._BasilSmoke.SetLocation(b.aLastHole.Location + vect(0,0,10));
            if (b.bHidden && b.FindClosestGrate() != None && MayShow(0, 0.3))
            {
                b.FindClosestGrate().OnEvent('rattle');
                Mgr.Player.ShakeView(0.5, 50, 50);
                b.FindClosestGrate().PlaySound(Sound'floor_grate_warning_rattle', SLOT_None, b.BasilSoundVolume,, b.BasilSoundRadius, 0.9);
            }
        }
    }
    if (b.bHidden != ((f & 2) != 0))
    {
        b.bHidden = (f & 2) != 0;
        if (!b.bHidden && b.BustOffTheGrate())
            shake = 2;
        if (!MayShow(1, 0.3))
            shake = 0;
        else if (b.bHidden)
            Mgr.Player.PlaySound(Sound'BasilAttackWarning00', SLOT_None, b.BasilSoundVolume,, b.BasilSoundRadius, 0.75);
        else if (shake == 2)
            Mgr.Player.ShakeView(1.5, 150, 150);
        else
            Mgr.Player.ShakeView(0.75, 50, 50);
    }
    if (n < 19 || b._AnimChannel == None)
        return;
    NeckGoal = FClamp(class'CoopManager'.static.PeerFloat(parts[11], 1), 0, 1);
    A = FoeAnim(parts[15]);
    if (A == '' || !b.HasAnim(A))
        return;
    if (A != b._AnimChannel.AnimSequence)
    {
        if (parts[18] == "1")
            b._AnimChannel.LoopAnim(A);
        else
            b._AnimChannel.PlayAnim(A);
        b._AnimChannel.AnimFrame = FClamp(class'CoopManager'.static.PeerFloat(parts[17], 1), 0, 1);
        if (MayShow(2, 0.3))
            BasilSound(b, string(A));
    }
    b._AnimChannel.AnimRate = class'CoopManager'.static.PeerFloat(parts[16], 100);
    b._AnimChannel.bAnimLoop = parts[18] == "1";
}

// Another sound or shake of kind i, as the partner's game says: not faster
// than the game has them.
function bool MayShow(int i, float gap)
{
    if (Mgr.Level.TimeSeconds < ShownAt[i] && ShownAt[i] - Mgr.Level.TimeSeconds <= gap)
        return false;
    ShownAt[i] = Mgr.Level.TimeSeconds + gap;
    return true;
}

// The sounds its own states make with these movements.
function BasilSound(Basilisk b, string anim)
{
    local Sound s;

    if (Left(anim, 4) ~= "snap" || Left(anim, 5) ~= "lunge")
    {
        b.PlayLungeSound();
        Mgr.Player.ShakeView(0.5, 75, 75);
        return;
    }
    if (anim ~= "Hiss")
        s = Sound'Basilisk_scream_blinded';
    else if (anim ~= "React" || anim ~= "InPain")
        s = Sound'Basilisk_scream_death';
    else if (anim ~= "Taunt")
        s = Sound'Basilisk_roar';
    else if (anim ~= "OutHole")
        s = Sound'BAS_OutHole';
    else if (anim ~= "sniff")
        s = Sound'Basilisk_sniff1';
    if (s == None || b._BasiliskHeadColObj == None)
        return;
    b._BasiliskHeadColObj.PlaySound(s, SLOT_None, b.BasilSoundVolume,, b.BasilSoundRadius, RandRange(0.9, 1.1));
    if (s != Sound'BAS_OutHole' && s != Sound'Basilisk_sniff1')
        Mgr.Player.ShakeView(1.5, 50, 50);
}

// EN, ED, EO, EB, EC, ES, EQ and GC from the partner. True if it was one of ours.
function bool PeerMessage(out string parts[24], int n)
{
    local int i, h;
    local HChar p;
    local vector L;
    local rotator R;
    local float d;
    local name A;

    if (parts[2] != "EN" && parts[2] != "ED" && parts[2] != "EO" && parts[2] != "EB" && parts[2] != "ES" && parts[2] != "EQ" && parts[2] != "GC"
        && parts[2] != "EL" && parts[2] != "ER" && parts[2] != "ET" && parts[2] != "EC")
        return false;
    if (n < 4 || Mgr.Player == None || ForLevel != Mgr.Level || !PartnerHere())
        return true;
    Tokens = FMin(FOE_BURST, Tokens + (Mgr.Level.TimeSeconds - TokensAt) * FOE_RATE);
    TokensAt = Mgr.Level.TimeSeconds;
    if (Tokens < 1)
        return true;
    Tokens -= 1;
    if (parts[2] == "ES")
    {
        PeerSpider(parts, n);
        return true;
    }
    if (parts[2] == "ER")
    {
        PeerFoe(parts, n);
        return true;
    }
    if (parts[2] == "EQ")
    {
        if (Mgr.bIsHost)
            Answer(parts[3], n > 4 && parts[4] == "1");
        return true;
    }
    i = FindFoe(parts[3]);
    if (parts[2] == "EO" && !Mgr.bIsHost && n >= 5 && parts[4] == "1" && i >= 0 && bNamed[i] == 0)
    {
        bNamed[i] = 1;
        if (bGone[i] != 0)
        {
            // beaten here before the host had it at all: said once more
            bGoneSent[i] = 0;
            GoneAt[i] = Mgr.Level.TimeSeconds;
            return true;
        }
    }
    // (one we have just beaten: the host may not know yet)
    if (parts[2] == "EO" && !Mgr.bIsHost && (i < 0 || (bGone[i] != 0 && Mgr.Level.TimeSeconds - GoneAt[i] > ASK_AGAIN)))
        AskFor(parts[3]);
    if (i < 0 || bGone[i] != 0)
        return true;
    p = Kept.Foes[i];
    if (p == None || p.bDeleteMe)
        return true;
    if (parts[2] == "ET")
    {
        if (n < 5)
            return true;
        // (we have just come: what they cut before us counts from afar, too)
        if (!Mgr.bIsHost || Tentacula(p) == None)
            Limbs.Heard(i, parts[4]);
        else
            Limbs.HeardGuest(i, Tentacula(p), parts[4], bMine[i] != 0,
                MetAt < CUT_EARLY && Mgr.Level.TimeSeconds < CUT_EARLY + BEAT_LATE,
                CoopExtMain(Mgr.Ext).World.GuestNear(p.Location, CUT_REACH));
        return true;
    }
    if (parts[2] == "EC")
    {
        if (Mgr.bIsHost)
            PeerGrabs(i);
        return true;
    }
    if (parts[2] == "GC")
    {
        PeerCaught(p);
        return true;
    }
    if (parts[2] == "EL")
    {
        if (Mgr.bIsHost || n < 5 || IsBoss(p) || IsGuard(p))
            return true;
        if (parts[4] == "1")
            NamedAt[i] = Mgr.Level.TimeSeconds;
        else if (!InScene(p) && !InBigScene())
            TakeAway(i);
        return true;
    }
    if (parts[2] == "EO")
    {
        // who runs it: only the host's word counts
        if (!Mgr.bIsHost && n >= 5)
        {
            // (said before the host knew that we have picked it up)
            if (parts[4] != "1" && bMine[i] != 0 && Mgr.Level.TimeSeconds - GrabAt[i] < GRAB_TIME && (n < 7 || parts[6] != "1"))
                return true;
            if (parts[4] == "1" && bMine[i] == 0 && n >= 6 && Kept.FoeAsleep[i] != 0 && !IsBoss(p))
                TakeDoes(i, int(parts[5]));
            bMine[i] = byte(parts[4] == "1");
            NamedAt[i] = Mgr.Level.TimeSeconds;
        }
        return true;
    }
    // the host takes the guest's word only for enemies it gave the guest (a
    // defeat may still be on its way when the host takes one back)
    if (Mgr.bIsHost && bMine[i] != 0 && ((parts[2] != "ED" && parts[2] != "EB") || !(RanHere(i, false) || (parts[2] == "EB" && (!bPartnerHere || Mgr.Level.TimeSeconds - MetAt < BEAT_LATE)))
        && !(parts[2] == "ED" && Eaten(p))))
        return true;
    if (parts[2] == "EB")
    {
        // (only the last hit may still be missing here)
        if (IsBoss(p) && bBeat[i] == 0 && (!Mgr.bIsHost || HealthOf(p) <= HitWorth(p) * (1 + int(HitsLeft[i]))))
            BossBeaten(i);
        return true;
    }
    // (a boss goes with its own defeat, never with a word from the guest)
    if (parts[2] == "ED" && ((Mgr.bIsHost && IsBoss(p)) || Tentacula(p) != None))
        return true;           // (a Tentacula never goes, only its arms)
    if (parts[2] == "ED")
    {
        bGone[i] = 1;
        // (the host says it once more: the guest may just have made a spider
        // again that it had beaten while alone)
        bGoneSent[i] = byte(!Mgr.bIsHost);
        GoneAt[i] = Mgr.Level.TimeSeconds;
        LastLoc[i] = p.Location;
        Mgr.LogMsg("enemy "$FName[i]$" defeated in "$Mgr.RemoteName$"'s game");
        bToGo[i] = 1 + byte(bPartnerHere && Mgr.Level.TimeSeconds - MetAt > END_AFTER);
        return true;
    }
    if (n < 13 || bMine[i] != 0 || Kept.FoeAsleep[i] == 0 || InBigScene())
        return true;
    L.X = class'CoopManager'.static.PeerFloat(parts[4], 1000000);
    L.Y = class'CoopManager'.static.PeerFloat(parts[5], 1000000);
    L.Z = class'CoopManager'.static.PeerFloat(parts[6], 1000000);
    d = VSize(L - p.Location);
    if (d > MAX_JUMP && Mgr.bIsHost)
    {
        if (!Mgr.bDowned)
        {
            bMine[i] = 1;
            BackAt[i] = Mgr.Level.TimeSeconds;
        }
        return true;
    }
    // (one of us is still in its other fight)
    if (Basilisk(p) != None && (n < 15 || ((int(parts[14]) & 8) != 0) != Basilisk(p).bDidFirstBattle))
        return true;
    if (!IsBoss(p) && n >= 15)
        TakeDoes(i, int(parts[14]));
    if (d > SNAP_DIST && (IsBoss(p) || (Does[i] & DOES_CARRIED) == 0))
        Place(i, L);
    NoteSpeed(i, L);
    GoalLoc[i] = L;
    bGoal[i] = 1;
    R = p.Rotation;
    R.Yaw = int(parts[7]) & 65535;
    if (IsBoss(p) && n >= 15)
    {
        R.Pitch = int(parts[13]) & 65535;
        if (parts[14] == "1" && bLaughs[i] == 0 && BossRailMove(p) != None && MayShow(4, 1.5))
            p.PlayDialogLoud("PC_PVS_happy01fx",,,,, RandRange(0.8, 1.2));
        bLaughs[i] = byte((int(parts[14]) & 1) != 0);
        if (Basilisk(p) != None)
            ShowBasil(Basilisk(p), int(parts[14]), parts, n);
    }
    p.SetRotation(R);
    p.DesiredRotation = R;
    // the game that runs it knows its health; not 0: dying is ED (the
    // game's own death there)
    if (IsBoss(p))
        BossHits(i, int(parts[8]));
    else
    {
        h = Clamp(int(parts[8]), 1, FullHealth[i] * 3);   // (another difficulty there)
        p.Health = h;
    }
    // (each comes and goes as an actor: not in a pause; the next EN says it again)
    if (GNOME(p) != None && n >= 15 && ((Does[i] & DOES_BEAN) != 0) != (JellybeanLowRes(GNOME(p).aHolding) != None)
        && Mgr.Level.Pauser == "" && MayShow(5, 0.1))
        HoldBean(GNOME(p), (Does[i] & DOES_BEAN) != 0);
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
            if (Basilisk(p) != None && MayShow(3, 0.3))
                BasilSound(Basilisk(p), string(A));
        }
        p.AnimRate = class'CoopManager'.static.PeerFloat(parts[10], 100);
        p.bAnimLoop = parts[12] == "1";
    }
    return true;
}

// The copy of a gnome: the bean it took is in its hand, or not any more.
static function HoldBean(GNOME g, bool bHolds)
{
    if (bHolds && g.aHolding == None)
        g.AttachBeanToGnome();
    else if (!bHolds && JellybeanLowRes(g.aHolding) != None)
        g.DestroyHolding();
}

// Every frame: a guard has just caught our player.
function WatchGuard(HChar h)
{
    if (!h.IsInState('CaughtHarry'))
    {
        if (CaughtBy == h.Name)
            CaughtBy = '';
        return;
    }
    if (CaughtBy == h.Name)
        return;
    CaughtBy = h.Name;
    if (PartnerHere())
        Mgr.SendPeer("GC|"$h.Name);
}

// A guard caught the partner: the others stop, until the scene that follows
// sends them back to their rounds.
function PeerCaught(HChar h)
{
    local int i;

    if (!IsGuard(h) || Mgr.Puppet == None || VSize(h.Location - Mgr.Puppet.Location) > CATCH_REACH
        || Mgr.Level.TimeSeconds - CaughtAt < CATCH_EVERY)
        return;
    // both at once: the host's counts
    if (Mgr.bIsHost)
        for (i = 0; i < NumFoes; i++)
            if (Alive(i) && Kept.Foes[i].IsInState('CaughtHarry'))
                return;
    CaughtAt = Mgr.Level.TimeSeconds;
    if (h.bUseDirector && h.Director != None)
        h.Director.HarryCaught();
    for (i = 0; i < NumFoes; i++)
        if (Alive(i) && IsGuard(Kept.Foes[i]))
        {
            if (Kept.FoeAsleep[i] != 0)
                Kept.FoeState[i] = 'LookForHarryIdle';
            else
                Kept.Foes[i].GotoState('LookForHarryIdle');
        }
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

// A player's spell is on its way to it: whoever runs it takes the hit (in
// the middle of a change it would meet a copy in both games).
function bool Aimed(HChar p)
{
    local baseSpell s;

    // (mostly none flies at all: one look for all of them)
    if (SpellsAt != Mgr.Level.TimeSeconds)
    {
        SpellsAt = Mgr.Level.TimeSeconds;
        bSpells = false;
        foreach Mgr.DynamicActors(class'baseSpell', s)
            bSpells = true;
    }
    if (!bSpells)
        return false;
    foreach Mgr.DynamicActors(class'baseSpell', s)
        if (!s.bDeleteMe && s.TargetActor == p && (s.Owner == Mgr.Player || s.Owner == Mgr.Puppet))
            return true;
    return false;
}

// The name of an enemy in both games; one that appeared later can have
// another one of its own here. Empty: not one of them.
function string NameOf(Actor a)
{
    local int i;

    for (i = 0; i < NumFoes; i++)
        if (Kept.Foes[i] == a)
            return FName[i];
    return "";
}

function Actor Named(string s)
{
    local int i;

    i = FindFoe(s);
    if (Alive(i))
        return Kept.Foes[i];
    return None;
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
            if (k == 5 || k == 6)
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

// One that flies is somewhere else by the time its place gets here.
function NoteSpeed(int i, vector L)
{
    local float since;
    local vector v;

    since = Mgr.Level.TimeSeconds - GoalAt[i];
    GoalAt[i] = Mgr.Level.TimeSeconds;
    if (bGoal[i] != 0 && since > 0 && since < LEAD_MOST && Kept.FoePhys[i] > 2 && !IsBoss(Kept.Foes[i])
        && (Does[i] & (DOES_CARRIED + DOES_FLY + DOES_STAY)) == 0)
    {
        v = (L - GoalLoc[i]) / FMax(since, SEND_EVERY);
        if (VSize(v) < FLIES_AT_MOST)
        {
            GoalSpeed[i] = (GoalSpeed[i] + v) * 0.5;
            return;
        }
    }
    GoalSpeed[i] = vect(0,0,0);
}

// Where it should be now (never beyond a wall).
function vector GoalNow(int i)
{
    local float since;
    local vector L;

    since = Mgr.Level.TimeSeconds - GoalAt[i];
    if (GoalSpeed[i] == vect(0,0,0) || since > LEAD_MOST)
        return GoalLoc[i];
    L = GoalLoc[i] + GoalSpeed[i] * (since + LEAD);
    if (!Kept.Foes[i].FastTrace(L, GoalLoc[i]))
        return GoalLoc[i];
    return L;
}

// Copies glide to where the partner's game has them; a snail's copy leaves
// its trail as the game does (stepping on it hurts, as there).
function MoveCopies(float dt)
{
    local int i;
    local HChar p;
    local vector d, was, goal;

    for (i = 0; i < NumFoes; i++)
    {
        if (Kept.FoeAsleep[i] == 0 || !Alive(i))
            continue;
        p = Kept.Foes[i];
        if (!IsBoss(p) && (Does[i] & DOES_CARRIED) != 0 && Mgr.Puppet != None)
        {
            Mgr.Puppet.CarriesAt = Mgr.Level.TimeSeconds;
            p.SetCollision(false, false, false);
            p.bCollideWorld = false;
            p.SetLocation(Mgr.Puppet.HandPlace());
            continue;
        }
        if (bGoal[i] != 0)
        {
            goal = GoalNow(i);
            d = goal - p.Location;
            if (VSize(d) > 1.0)
            {
                was = p.Location;
                Place(i, was + d * FMin(1.0, dt * 10.0));
                // (it stands on something our floor is below of: no nearer
                // however often it tries)
                if (VSize(goal - p.Location) > VSize(d) * (1.0 - FMin(1.0, dt * 10.0) * 0.25)
                    && !IsBoss(p) && !AtPlayer(p))
                    PutThere(p, was + d * FMin(1.0, dt * 10.0));
                // (a corner of a wall between: past it at once)
                if (VSize(p.Location - was) < 0.1 && !AtPlayer(p))
                    PutThere(p, goal);
                // (our own player stands in its way: past them at once; on
                // the very place: it waits)
                if (VSize(d) > BLOCKED_OFF && VSize(p.Location - was) < 1.0 && !IsBoss(p))
                {
                    Place(i, goal);
                    if (VSize(p.Location - goal) > VSize(d) * 0.5)
                        p.SetLocation(was);
                }
            }
        }
        if (orangesnail(p) != None)
            orangesnail(p).DoTrailUpdates(dt);
        if (Basilisk(p) != None)
            MoveBasil(Basilisk(p), dt);
    }
}

// What its own Tick does for the look and for its bite, which hurts whoever
// it reaches in this game.
function MoveBasil(Basilisk b, float dt)
{
    b.HarryDamageTimer += dt;
    if (!b.bDidFirstBattle)
        b.AnimFrame += (NeckGoal - b.AnimFrame) * FMin(1.0, dt * 10.0);
    if (b._BasiliskHeadColObj != None && b._BasiliskHeadColObj2 != None)
        b._BasiliskHeadColObj2.MoveSmooth(b._BasiliskHeadColObj.Location + vector(b.BoneRot('ani_Bone26')) * 60 - b._BasiliskHeadColObj2.Location);
}

// One that walks stands on our floor (the partner's place can be a little
// off, or inside the floor, where the game does not put it at all). On a slope
// the floor under its middle is too low for it, and some stand a bit in the
// floor from the start: the game pushes it aside there. The partner's own place
// then, just as it is.
function Place(int i, vector L)
{
    local HChar p;
    local vector HitL, HitN, theirs, was;

    p = Kept.Foes[i];
    was = p.Location;
    theirs = L;
    if (Kept.FoePhys[i] == 1 && Aragog(p) == None && p.Trace(HitL, HitN, L - vect(0,0,120), L + vect(0,0,40), false) != None)
        L.Z = HitL.Z + p.CollisionHeight;
    if (!p.SetLocation(L))
        p.SetLocation(L + vect(0,0,4));
    // (Peeves goes through walls)
    if (p.Region.ZoneNumber == 0)
        p.SetLocation(was);
    if (VSize(p.Location - L) >= PUSHED_OFF && !IsBoss(p))
        PutThere(p, theirs);
}

// Just there, whatever our walls and floor say (a player in the way counts).
// Never outside the world: it would fall out of it and be gone.
function PutThere(HChar p, vector L)
{
    local bool bWorld;
    local vector was;

    was = p.Location;
    bWorld = p.bCollideWorld;
    p.bCollideWorld = false;
    p.SetLocation(L);
    if (p.Region.ZoneNumber == 0)
        p.SetLocation(was);
    p.bCollideWorld = bWorld;
}

// Our own player stands right at it, and in its way (small spiders pass).
function bool AtPlayer(HChar p)
{
    local vector d;

    d = p.Location - Mgr.Player.Location;
    return p.bBlockPlayers && Abs(d.Z) < p.CollisionHeight + Mgr.Player.CollisionHeight + PUSHED_OFF
        && VSize(d * vect(1,1,0)) < p.CollisionRadius + Mgr.Player.CollisionRadius + PUSHED_OFF;
}

// Its own thinking off: the partner's game runs it.
function Copy(int i)
{
    local HChar p;

    p = Kept.Foes[i];
    if (Kept.FoeAsleep[i] != 0)
    {
        // a cutscene let it go: off again
        if (p.GetStateName() != CopyState[i] && !Mgr.InCutscene())
        {
            if (IsGuard(p))
                Kept.FoeState[i] = p.GetStateName();    // (sent back to its round)
            Freeze(i);
        }
        return;
    }
    // (it has our player: what follows must come)
    if (p.IsInState('CaughtHarry'))
        return;
    LetGo(p);
    // (the head it holds stays in our game: CoopExtHeads tells the partner)
    if (GNOME(p) != None && HorklumpsHead(GNOME(p).aHolding) != None)
        GNOME(p).DropHorklumpHead();
    Does[i] = DoesOf(i);
    Kept.FoeState[i] = GoesOn(p, Does[i], p.GetStateName());
    Kept.FoePhys[i] = p.Physics;
    Kept.FoeAsleep[i] = 1;
    bGoal[i] = 0;
    // (idle: the sword's fire does nothing to this copy)
    if (Basilisk(p) != None)
    {
        Basilisk(p).bIdleState = true;
        NeckGoal = p.AnimFrame;
    }
    Freeze(i);
}

function Freeze(int i)
{
    local HChar p;

    p = Kept.Foes[i];
    if (Kept.LiesDead(p))
        Kept.Lie(p);
    else
        p.GotoState('');
    p.Acceleration = vect(0,0,0);
    p.Velocity = vect(0,0,0);
    p.SetPhysics(PHYS_None);
    p.bThrownObjectDamage = false;      // (a poison cloud: it counts where the enemy runs)
    p.bDespawnable = false;             // (nor does a hole take it: the partner's game says so)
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
    local float d;

    if (Kept.FoeAsleep[i] == 0)
        return;
    // (on its way there it may just be inside a wall)
    if (Alive(i) && bGoal[i] != 0 && !IsBoss(Kept.Foes[i]) && (Does[i] & (DOES_CARRIED + DOES_FLY)) == 0
        && !InScene(Kept.Foes[i]))
    {
        d = VSize(GoalLoc[i] - Kept.Foes[i].Location);
        if (d > PUSHED_OFF && d < SNAP_DIST)
            PutThere(Kept.Foes[i], GoalLoc[i]);
    }
    if (Alive(i) && Aragog(Kept.Foes[i]) != None)
        LiveAragog(i);
    else if (Alive(i) && Basilisk(Kept.Foes[i]) != None)
        LiveBasil(Basilisk(Kept.Foes[i]), i);
    else if (Alive(i) && Kept.Foes[i].GetStateName() != CopyState[i])
        Kept.FoeState[i] = Kept.Foes[i].GetStateName();     // a scene has it
    if (Alive(i))
        WakeOne(Kept, i);
    Kept.FoeAsleep[i] = 0;
}

// The scene in which he comes down sends him a trigger, on which he moves the
// place where Harry is put from the pit to its edge and clears the spiders
// away. He misses it, for he is still turning: Harry would fall.
function AragogFalls(Aragog a)
{
    local AragogHarrySafeZone z;

    if (a.cutSceneCounter != 2 || a.bPhaseOneOver || a.GetStateName() != 'stateTurningTo' || !Mgr.InCutscene())
        return;
    foreach Mgr.AllActors(class'AragogHarrySafeZone', z)
        break;
    if (z == None || VSize((z.Location - a.vHome) * vect(1,1,0)) > PIT_EDGE)
        return;
    a.MoveAwayFromThePit();
    a.destroyAllSpiders();
}

// He begins with a new attack of his own, never in the middle of one the
// partner's game did; far from his place he walks back first.
function LiveAragog(int i)
{
    local Aragog a;

    a = Aragog(Kept.Foes[i]);
    if (a.GetStateName() != CopyState[i])
        Kept.FoeState[i] = a.GetStateName();    // a scene has him
    else if (a.bPhaseOneOver)
    {
        Kept.FoeState[i] = 'stateHarryHunting';
        if (VSize(a.Location - a.vHome) > 60)
            Kept.FoeState[i] = 'stateGoHome';
        a.AttackTime = 1.5;
        a.bMove = false;
        a.bOnMyWeb = false;
    }
}

// It starts over with a wait; one that is out of its hole goes back first.
function LiveBasil(Basilisk b, int i)
{
    b.bIsDodging = false;
    b.bAttackAfterBeingHit = false;
    if (b.GetStateName() != CopyState[i])
    {
        Kept.FoeState[i] = b.GetStateName();    // a scene has it
        return;
    }
    b.WaitingState = 'stateWait1';
    b.BasilNextState = 'stateWait1';
    b.AttackTimer = 1.5;
    b.ActualYaw = b.AnimFrame / 0.967 * 180.0 - 90.0;
    b.DesiredYaw = b.ActualYaw;
    if (b.bDidFirstBattle)
    {
        b.WaitingState = 'stateWait2';
        b.BasilNextState = 'stateRetreat';
        b.bRotateToDesired = true;
    }
    Kept.FoeState[i] = b.WaitingState;
    if (b.bDidFirstBattle && !b.bHidden)
        Kept.FoeState[i] = 'stateRetreat';
}

// A save has our copies in it as they were, asleep: awake again after the
// load, else the ones we run ourselves would stand still for good.
static function Wake(CoopKeep k)
{
    local int i;

    for (i = 0; i < ArrayCount(k.Foes); i++)
        if (k.FoeAsleep[i] != 0 && k.Foes[i] != None && !k.Foes[i].bDeleteMe)
            WakeOne(k, i);
}

static function WakeOne(CoopKeep k, int i)
{
    local HChar p;
    local Aragog a;

    p = k.Foes[i];
    if (Basilisk(p) != None)
        Basilisk(p).bIdleState = false;
    // (it was in the hand of the partner's figure)
    if ((GNOME(p) != None || Imp(p) != None) && !p.bCollideActors && p.Owner == None)
        OutOfHand(p);
    p.bThrownObjectDamage = p.default.bThrownObjectDamage;
    p.bDespawnable = DiesInHoles(p);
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
    switch (k.FoePhys[i])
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
    // (put to sleep on its path through the air: a pixie that falls and lands
    // dies, and only its last state lets it fall)
    if (p.IsA('CornishPixie') && k.FoeState[i] != 'stateDying')
        p.SetPhysics(PHYS_Flying);
    if (k.LiesDead(p))
    {
        // (at Aragog's they do not stay)
        foreach k.AllActors(class'Aragog', a)
            break;
        if (a != None)
            p.Destroy();
        else
            k.LayDown(p);
        return;
    }
    if (k.FoeState[i] == p.Class.Name || k.FoeState[i] == '')
        p.GotoState('');
    else if (p.GetStateName() != k.FoeState[i])
        p.GotoState(k.FoeState[i]);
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

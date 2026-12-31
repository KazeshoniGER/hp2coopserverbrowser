//================================================================================
// CoopKeep - remembers actors for the extension.
//
// The parts of HP2CoopExt are plain objects. When a destroyed actor is freed
// (at every save), the engine clears references to it only inside actors: a
// plain object would keep pointing at freed memory and crash the game at the
// next look. So every actor remembered longer than one frame is kept here.
// A reference may become None at any time.
//================================================================================

class CoopKeep extends Info;

// CoopExtCutscene
var Mover TestDoor;             // CoopExtPlayTest
var CutScene CutSeen[160];
var CutScene MoreDeferred[4];  // those after DeferredCut
var CutScene DeferredCut;     // our held cutscene, plays after the partner's
var CutScene BarrierCut;
var CutScene EarlyCut;        // walked into while another was about to take us: after it
var CutScene AloneCut;        // playing without the partner: skipping needs no vote
var CutScene OwnTalk;         // CoopExtTalk: a short scene that has our figure or view
var CutScene NextTalk;        // ... ours, waiting until SideTalk has ended
var CutScene SideTalk;        // ... the small talk that plays beside us, whoever walked into it
var CoopStandIn Mate, Lens;
var CutScene CutKnown[160];   // the cutscenes whose script was read (CutFacts)

// CoopExtFoes
var HChar Foes[128];
var byte FoeAsleep[128];      // a copy: its state and movement before, to wake it after a load
var name FoeState[128];
var byte FoePhys[128];
var ESpellType FoeSpell[128]; // the spell that works on it

// CoopExtCrowd
var CoopCrowdMaker Maker;
var HChar Walkers[256];
var CreatureGenerator Gens[64];

// CoopExtGoodies
var HProp Placed[1000];       // here when the map started, or kept for this game alone
var int NumPlaced, PlacedHint; // entries used; where the search starts
var HProp Item[256];          // thrown out with the partner here: the same in both games

var ChocolateFrog Frogs[32];

// CoopExtShots
var Actor Seen[256];          // shots already sent or not ours
var Actor Mirror[32];         // shots from the partner

// CoopExtHeads
var HorklumpsHead Heads[32];

// CoopExtOdds
var SpongifyPad Pads[64];
var Characters Sellers[16];
var SleepingGoyle Goyle;

// CoopExtShop
var Characters ShopSeller[32]; // who sells something here
var CoopVendor ShopMine;       // our own sale
var Characters ShopTheirs;     // the seller the partner buys from

// CoopExtMatch
var Duellist DuelOp;     // the opponent, kept from the start
var ParticleFX HChargeFX;      // the glow on the partner's wand
var CoopExtWatchCam WatchCam;
var HProp Bottle;              // watching: what the partner's figure drinks from
var baseWand WatchWand;        // an unseen wand at the partner's figure: its spells' size and position

// CoopExtQuidWatch
var Pawn AI[32];

// CoopExtWorld
var Mover Movers[512];
var Triggers Trigs[256];

// CoopExtCounts
var CoopCountEar Ears[40];
var CountdownTimerManager Clocks[8]; // (CoopExtTimers)
var ChallengeScoreManager Score;    // (CoopExtTimers)

// CoopExtSpawns
var CoopSpawnEar SpawnEars[64];

// CoopExtObstacles
var Actor Obst[256];
var BoulderChase Roller;
var bool bTurns;              // looked for them
var Trigger TurnTrig[8];      // triggers that switch each other in turn ...
var Mover TurnDoor[8];        // ... by this door
var byte TurnOpen[8];         // ... and which of them work while it is open

// CoopExtGates
var Trigger Held[32];         // triggers of doors that wait for both players
var Actor Shutters[32];       // ... that shut one again and again (Trigger, ElevatorTrigger)
var CoopDoorWait Waits[32];   // doors that wait themselves

// CoopExtCheck
var Actor Obj[1200];

// (another class can only read lists of less than 4096 bytes)
function Actor ObjAt(int i)
{
    return Obj[i];
}

function SetObj(int i, Actor a)
{
    Obj[i] = a;
}

function Mover MoverAt(int i)
{
    if (i < 0)
        return None;
    return Movers[i];
}

function SetMover(int i, Mover m)
{
    Movers[i] = m;
}

// (a plain object does not know the names of the spells)
function NoteSpell(int i, HChar c)
{
    FoeSpell[i] = c.eVulnerableToSpell;
    if (firecrab(c) != None || orangesnail(c) != None || FoeSpell[i] == SPELL_None)
        FoeSpell[i] = c.default.eVulnerableToSpell;
    if (SpikyPlant(c) != None || Tentacula(c) != None)
        FoeSpell[i] = SPELL_None;
}

function bool HasSpell(int i)
{
    return FoeSpell[i] != SPELL_None;
}

function bool IsSafe(Actor a)
{
    return a.eVulnerableToSpell == SPELL_None;
}

function bool IsFlipped(Actor a)
{
    return a.eVulnerableToSpell == SPELL_Flipendo;
}

function SetSpell(int i, bool bSafe, bool bBack)
{
    if (bSafe)
        Foes[i].eVulnerableToSpell = SPELL_None;
    else if (bBack && (firecrab(Foes[i]) != None || orangesnail(Foes[i]) != None))
        Foes[i].eVulnerableToSpell = SPELL_Flipendo;
    else
        Foes[i].eVulnerableToSpell = FoeSpell[i];
}

// A large spider that is beaten stays lying on its back. (One that has only
// just appeared has no hits left either, until the game gives it some.)
static function bool LiesDead(Actor a)
{
    return SpiderLarge(a) != None && SpiderLarge(a).numSpells <= 0 && SpiderLarge(a).numSpellsDefault > 0
        && (!a.bCollideActors || a.IsInState('HitBySpell') || a.IsInState('OutForTheCount'));
}

// Its last state without the code of it (there is no such label): that has
// run where it was beaten. A scene leaves one in this state alone.
static function Lie(Actor a)
{
    a.GotoState('OutForTheCount', 'Lies');
}

// ... nothing hits it there, and everybody walks through it.
static function LayDown(Actor a)
{
    a.eVulnerableToSpell = SPELL_None;
    a.SetCollision(false, false, false);
    a.LoopAnim('idleOnBack');
    Lie(a);
}

// No spell does anything to it any more.
function NoSpell(Actor a)
{
    a.eVulnerableToSpell = SPELL_None;
}

// The level is always read in the same order, so the next one asked for is
// mostly the entry after the last one found: only that one is looked at.
function bool NextPlaced(HProp p)
{
    while (PlacedHint < NumPlaced && Placed[PlacedHint] == None)
        PlacedHint++;
    if (PlacedHint >= NumPlaced)
    {
        PlacedHint = 0;
        while (PlacedHint < NumPlaced && Placed[PlacedHint] == None)
            PlacedHint++;
    }
    if (PlacedHint >= NumPlaced || Placed[PlacedHint] != p)
        return false;
    PlacedHint++;
    return true;
}

function bool IsPlaced(HProp p)
{
    local int i, k;

    k = PlacedHint;
    for (i = 0; i < NumPlaced; i++)
    {
        if (k >= NumPlaced)
            k = 0;
        if (Placed[k] == p)
        {
            PlacedHint = k + 1;
            return true;
        }
        k++;
    }
    return false;
}

// False: no room left. An entry is never pushed out, the guest's game
// would take that item for one it threw out itself.
function bool AddPlaced(HProp p)
{
    local int i;

    if (NumPlaced < ArrayCount(Placed))
    {
        Placed[NumPlaced++] = p;
        return true;
    }
    for (i = 0; i < NumPlaced; i++)
        if (Placed[i] == None)
        {
            Placed[i] = p;
            return true;
        }
    return false;
}

function ClearPlaced()
{
    local int i;

    for (i = 0; i < NumPlaced; i++)
        Placed[i] = None;
    NumPlaced = 0;
    PlacedHint = 0;
}

defaultproperties
{
    bHidden=True
}

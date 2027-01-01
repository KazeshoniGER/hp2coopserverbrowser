//================================================================================
// CoopExt - the docking point for our own package HP2CoopExt.u.
//
// Our features live in HP2CoopExt.u (class HP2CoopExt.CoopExtMain extends this
// class). HGame only knows this empty base: Unreal 1 does not allow two
// packages to depend on each other, so HGame calls these functions and the
// extension overrides them. If HP2CoopExt.u is missing or broken, the base
// does nothing and the game plays like the plain co-op mod.
//================================================================================

class CoopExt extends Object;

var CoopManager Mgr;

function Init(CoopManager m)
{
    Mgr = m;
}

// Name and version of the extension, for the log.
function string Describe()
{
    return "";
}

// HUD hook (CoopHud.PostRender, after the game's own HUD).
function DrawHud(Canvas Canvas, HPHud Hud);

// ---- characters (HP2CoopExt.CoopCharacters) ---------------------------------
// Without the extension everyone plays Harry.

// A character id from the launcher or the partner, made safe ("HARRY" if
// unknown).
function string SanitizeChar(string id)
{
    return "HARRY";
}

// Put the character's model on A. True if the model changed.
function bool ApplyChar(Actor A, string id, Mesh HarryMesh, optional bool bForce)
{
    return false;
}

// Quidditch: put the character's broom model on the broom figure A.
function bool ApplyBroom(Actor A, string id)
{
    return false;
}

// Harry's skins off a figure that is not Harry. True: there were some.
function bool BareLook(Actor A)
{
    return false;
}

// The animation set for a model.
function Animation AnimsFor(Mesh M)
{
    return Animation(DynamicLoadObject("HPModels.skHarryAnims", class'Animation'));
}

// Wand size and voice pitch for a character (1 = Harry's).
function float WandScale(string id)
{
    return 1.0;
}

function float VoicePitch(string id)
{
    return 1.0;
}

// ---- chapter start (launcher) ----------------------------------------------

// State and spells are set, the map loads anew right after this.
function ChapterStart();

// ---- game loop and network -------------------------------------------------

// Every frame of the CoopManager (also while paused).
function Tick(float dt);

// Every frame while the game is paused (ESC menu, or waiting for a partner
// who dropped out); nothing else of the mod runs then.
function PausedTick(float dt);

// The load or map change we let go of the partner for did not happen.
function LevelStayed();

// A new level or situation: forget per-level state.
function LevelReset();

// The connection started over: queued messages are gone.
function LinkReset();

// A message of ours the co-op mod does not know (protocol already checked).
// Remote input: check every field. True if it was handled.
function bool PeerMessage(out string parts[24], int n)
{
    return false;
}

// The quick save (or quick load) key. True: done for both games.
function bool QuickKey(bool bLoad)
{
    return false;
}

// ---- ESC menu (CoopInGamePage) ---------------------------------------------

function MenuTick(FEInGamePage P, float dt);
function MenuBeforePaint(FEInGamePage P);
function MenuPaintCount(FEInGamePage P, Canvas C, float fScaleFactor);

// Kind: 1 = click, 2 = mouse enter, 3 = mouse leave. True if handled (the
// page does nothing more with it).
function bool MenuNotify(FEInGamePage P, UWindowDialogControl C, int Kind)
{
    return false;
}

// ---- the Quidditch board's page (CoopQuidPage) ------------------------------

function BoardTick(FEQuidPage P, float dt);
function BoardPaint(FEQuidPage P, Canvas C);
function BoardClick(FEQuidPage P, UWindowDialogControl C);

// The skip key in a co-op cutscene (CoopHarry): only the extension skips.
function SkipPressed();

// ---- reviving (the unconscious state itself stays in HGame) ----------------

// Every frame while we are up and connected.
function ReviveTick(float dt);

// A spell touched the unconscious partner, or was released at it.
function SpellHitPuppet();

// Casting at the unconscious partner (no incantation then).
function bool IsReviveCast()
{
    return false;
}

// A message for the player (already filled in). True if the extension shows
// it; otherwise it goes to the console line.
function bool ShowMessage(string s)
{
    return false;
}

// ---- cutscenes and shared saves (the figures' states stay in HGame) ---------

// Called by every cutscene before it plays. True: held (we wait).
function bool HoldCutscene(CutScene c)
{
    return false;
}

function bool CutsceneHeld()
{
    return false;
}

// A cutscene is about to take our figure while we are unconscious.
function WakeForCapture();

// What our own game wants to do. True: not now, the host is asked.
function bool CatchLoad()
{
    return false;
}

function bool CatchTravel(string map)
{
    return false;
}

function bool CatchSave()
{
    return false;
}

// ---- duels watched by the partner (HP2CoopExt) -------------------------------

// Guest: true = the host leads us from map to map a lot: not again so soon.
function bool FollowSlowly()
{
    return false;
}

// Guest: false = the host has led us from map to map too often.
function bool MayFollow()
{
    return true;
}

// Our duel, a jinx twists our words: true = said here, and the watcher told.
function bool Babble()
{
    return false;
}

// No spells of our own (we watch the partner's duel).
function bool BlockSpells()
{
    return false;
}

// An enemy's name in both games ("": not one), and the one of that name.
function string FoeName(Actor a)
{
    return "";
}

function Actor FoeNamed(string s)
{
    return None;
}

// The mouse chooses something on the screen: its click is no spell.
function bool MouseTaken()
{
    return false;
}

// Spells from the partner's figure may come into our world.
function bool AllowPeerSpell()
{
    return true;
}

// A spell cast by someone else than our own figure (the duel opponent).
function OtherSpell(baseSpell s, Actor by);

// A spell bounced off by's shield.
function SpellReflected(baseSpell s, Actor by);

// A spell got its flight direction.
function SpellAimed(baseSpell s);

// A spell hit hit (its hit effects were just shown).
function SpellHit(baseSpell s, Actor hit, vector loc);

// True: this spell only shows what happens in the partner's game, it
// touches nothing itself.
function bool ShowOnlySpell(baseSpell s)
{
    return false;
}

// True: a hits a copy of something the partner's game runs; the hit shows
// its effects here, the damage is done there.
function bool HitShownOnly(Actor a)
{
    return false;
}

// The local player picked p up. True: the extension tells the partner itself
// (an item thrown out by a chest, the same in both games).
function bool OwnPickup(HProp p)
{
    return false;
}

// Host: a pickup from afar, told late after a break in the connection. True: it
// counts all the same.
function bool LateFind(HProp p)
{
    return false;
}

// A number for what p is (both games have the same list), -1: not in it.
function int PickKind(HProp p)
{
    return -1;
}

// True: p was in the level from the start (the same name in both games).
function bool LevelsOwn(HProp p)
{
    return false;
}

// The partner picked this up; it goes from our game.
function PeerTook(HProp p);

// Host: the guest has been walking for a while (no jump across the map).
function bool PeerSettled()
{
    return true;
}

// ... and how often they have jumped.
function int PeerJumps()
{
    return 0;
}

// The partner's next place has arrived (several can in one frame).
function PeerMoved()
{
}

// They picked up something that is not here, or here one of the shared ones.
function PeerTookSaved(int k, vector loc)
{
}

// Guest: true: our world is surely not the host's any more.
function bool OldWorld()
{
    return false;
}

// True: p is such a shared item; a pickup by name never stands for it.
function bool SharedPickup(HProp p)
{
    return false;
}

// True: the partner's figure is not shown (it waits outside our duel).
function bool HidePartner()
{
    return false;
}

// The wand a partner's spell is cast from (sets its size), or None.
function baseWand RemoteSpellWand()
{
    return None;
}
// We picked something up and told the partner so.
function TookItem(string body);

// This word is of a world the partner has left: not sent.
function bool KeepBack(string kind)
{
    return false;
}

function OnSaveBookTaken(SavePoint b);


//================================================================================
// CoopExtSave - shared saves: every save is made in both games (save books,
// level start), so "both unconscious" loads the same save in both; a save
// book taken by one player goes away for the other; a real death (boss
// fight) loads the save in both games.
//================================================================================

class CoopExtSave extends Object;

var CoopManager Mgr;
var CoopExtCutscene Cut;
var bool bSavePending;        // make a save as soon as it is safe
var bool bLevelStart;         // ... the one of a level start
var config int LastPeerDeath;  // wall clock of the last partner death we loaded for (kept across the load)
var float SaveTokens, SaveTokensAt; // saves the partner may still cause (refilled over time)
var bool bPeerSave;            // the pending save is the partner's
const PEER_DEATH_EVERY = 30;   // a partner cannot make us load again and again
const PEER_SAVE_EVERY = 20.0;  // the partner's saves: a few at once, then one in this time (the
const PEER_SAVE_BURST = 3.0;   // others come later: both games should have the same last save)
var int SentSpells;            // our spell book as last told to the partner
var float SpellsSentAt;
const SPELLS_EVERY = 10.0;

function Init(CoopManager m, CoopExtCutscene c)
{
    Mgr = m;
    Cut = c;
    LevelReset();
}

// New level or loaded save: a save of this level, so that "both
// unconscious" never loads an older one (games started from the launcher
// have none yet).
function LevelReset()
{
    bSavePending = true;
    bLevelStart = true;
    bPeerSave = false;
    SaveTokens = PEER_SAVE_BURST;
    SaveTokensAt = Mgr.Level.TimeSeconds;
    Mgr.bSaveFromPeer = false;
    SpellsSentAt = -100;
}

// The spells a player learns (lessons). Both play the same story, so a
// spell one of us has learned is learned by both: a lesson the partner's
// cutscene cut short, or one finished while the other was away.
function class<baseSpell> BookSpell(int i)
{
    switch (i)
    {
        case 0: return class'spellFlipendo';
        case 1: return class'spellLumos';
        case 2: return class'spellAlohomora';
        case 3: return class'spellSkurge';
        case 4: return class'spellRictusempra';
        case 5: return class'spellDiffindo';
        case 6: return class'spellSpongify';
    }
    return None;
}

function int OwnSpells()
{
    local int i, m;

    for (i = 0; i < 7; i++)
        if (Mgr.Player.SpellBook[BookSpell(i).default.SpellType] != None)
            m = m | (1 << i);
    return m;
}

// Only the seven spells above, by number: nothing else can be added.
function TakeSpells(int m)
{
    local int i;
    local class<baseSpell> s;

    if (Mgr.Player == None)
        return;
    for (i = 0; i < 7; i++)
    {
        s = BookSpell(i);
        if ((m & (1 << i)) != 0 && Mgr.Player.SpellBook[s.default.SpellType] == None)
        {
            Mgr.Player.AddToSpellBook(s);
            Mgr.LogMsg("spell "$string(s.Name)$" learned (the partner has it)");
        }
    }
}

function SpellsTick()
{
    local int m;

    if (!Mgr.bConnected || Mgr.Player == None)
        return;
    m = OwnSpells();
    if (m != SentSpells || Mgr.Level.TimeSeconds - SpellsSentAt > SPELLS_EVERY)
    {
        SentSpells = m;
        SpellsSentAt = Mgr.Level.TimeSeconds;
        Mgr.SendPeer("SPELLS|"$m);
    }
}

// DEATH / SAVEBOOK / SPELLS / SAVE from the partner. True if it was one of ours.
function bool PeerMessage(out string parts[24], int n)
{
    if (parts[2] == "DEATH")
    {
        // the partner died for real (boss fight): load the save as well
        if (n >= 4 && parts[3] == Mgr.MapName() && Mgr.Player != None && !Mgr.InCutscene()
            && Mgr.WallPassed(LastPeerDeath, PEER_DEATH_EVERY))
        {
            LastPeerDeath = Mgr.WallSeconds();
            default.LastPeerDeath = LastPeerDeath;
            SaveConfig();
            Mgr.LogMsg(Mgr.RemoteName$" died: loading the last save");
            Mgr.Player.CoopSoloDeath(false);
        }
    }
    else if (parts[2] == "SAVEBOOK")
    {
        // only a save book of this map with exactly that plain name
        if (n >= 5 && parts[3] == Mgr.MapName() && class'CoopManager'.static.SafeMapName(parts[4]))
            TakeSaveBook(parts[4]);
    }
    else if (parts[2] == "SPELLS")
    {
        if (n >= 4)
            TakeSpells(int(parts[3]) & 127);
    }
    else if (parts[2] == "SAVE")
    {
        if (n >= 4 && parts[3] == Mgr.MapName() && (!bSavePending || bLevelStart))
        {
            bSavePending = true;
            bPeerSave = true;
        }
    }
    else
        return false;
    return true;
}

function OnSoloDeath()
{
    Mgr.SendPeer("DEATH|"$Mgr.MapName());
}

function OnSaveBookTaken(SavePoint b)
{
    if (b != None)
        Mgr.SendPeer("SAVEBOOK|"$Mgr.MapName()$"|"$string(b.Name));
}

function TakeSaveBook(string bookName)
{
    local SavePoint b;

    foreach Mgr.AllActors(class'SavePoint', b)
        if (string(b.Name) ~= bookName)
        {
            b.TakenByPartner();
            if (Mgr.MayPeerSay())
                Mgr.LogMsg("save book "$bookName$" taken by "$Mgr.RemoteName);
            return;
        }
}

function OnLocalSave()
{
    Mgr.SendPeer("SAVE|"$Mgr.MapName());
}

// A save asked for (partner's save book, level start) waits until we walk
// normally: not in a cutscene, not unconscious, not waiting or getting up.
function Tick(float dt)
{
    SpellsTick();
    if (!bSavePending || Mgr.Player == None || Mgr.InCutscene() || Mgr.bDowned || Cut.Kept.PendingCut != None || Cut.Kept.BarrierCut != None
        || Mgr.Level.TimeSeconds < Mgr.JustTraveledUntil || Mgr.MyHudHealth(false) <= 0
        || !Mgr.Player.IsInState('PlayerWalking'))
        return;
    // a level start is saved for both; a loaded save is that place already
    // (known only now: while a level starts the URL is still the old one)
    if (bLevelStart)
    {
        bLevelStart = false;
        if (InStr(Caps(Mgr.Level.GetURLMap()), ".USA") >= 0)
        {
            bSavePending = bPeerSave;   // one the partner made meanwhile
            return;
        }
    }
    if (bPeerSave)
    {
        SaveTokens = FMin(PEER_SAVE_BURST, SaveTokens + (Mgr.Level.TimeSeconds - SaveTokensAt) / PEER_SAVE_EVERY);
        SaveTokensAt = Mgr.Level.TimeSeconds;
        if (SaveTokens < 1)
            return;
        SaveTokens -= 1;
    }
    bPeerSave = false;
    bSavePending = false;
    Mgr.bSaveFromPeer = true;
    Mgr.Player.SaveGame();
    Mgr.bSaveFromPeer = false;
    Mgr.LogMsg("saved (shared save)");
}

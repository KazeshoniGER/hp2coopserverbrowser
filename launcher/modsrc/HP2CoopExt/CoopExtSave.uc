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
    Mgr.bSaveFromPeer = false;
}

// DEATH / SAVEBOOK / SAVE from the partner. True if it was one of ours.
function bool PeerMessage(out string parts[24], int n)
{
    if (parts[2] == "DEATH")
    {
        // the partner died for real (boss fight): load the save as well
        if (n >= 4 && parts[3] == Mgr.MapName() && Mgr.Player != None && !Mgr.InCutscene())
        {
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
    else if (parts[2] == "SAVE")
    {
        if (n >= 4 && parts[3] == Mgr.MapName())
            bSavePending = true;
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
    if (!bSavePending || Mgr.Player == None || Mgr.InCutscene() || Mgr.bDowned || Cut.PendingCut != None || Cut.BarrierCut != None
        || Mgr.Level.TimeSeconds < Mgr.JustTraveledUntil || Mgr.MyHudHealth(false) <= 0
        || !Mgr.Player.IsInState('PlayerWalking'))
        return;
    bSavePending = false;
    Mgr.bSaveFromPeer = true;
    Mgr.Player.SaveGame();
    Mgr.bSaveFromPeer = false;
    Mgr.LogMsg("saved (shared save)");
}

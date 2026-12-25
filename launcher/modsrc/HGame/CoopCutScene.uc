//================================================================================
// CoopCutScene: cutscenes in co-op.
// Before one plays, the extension is asked: a big one is held for a moment and
// starts in both games together, a small talk plays beside both players
// (see CoopExtCutscene and CoopExtTalk in HP2CoopExt).
//================================================================================

class CoopCutScene injects CutScene;

function Play()
{
    local CoopManager m;

    if (harry(Level.PlayerHarryActor) != None)
        m = harry(Level.PlayerHarryActor).GetCoop();
    if (m != None && m.HoldCutscene(self))
        return;
    Super.Play();
}

//================================================================================
// CoopCutScene: cutscenes in co-op.
// When a cutscene is triggered while both players are up and the partner is
// not near, it is held: the triggering player waits (frozen) until the
// partner arrives, then it plays in both games (see CoopManager).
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

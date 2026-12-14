//================================================================================
// CoopSavePoint - injected into the save book. Taking a book saves both
// games (CoopHarry.SaveGame); here the book also disappears in the
// partner's game, so it cannot be taken there a second time.
//================================================================================

class CoopSavePoint injects SavePoint;

function OnSaveGame()
{
    local CoopManager m;

    if (PlayerHarry != None && PlayerHarry.GetHealthCount() > 0 && bActive)
    {
        m = PlayerHarry.GetCoop();
        if (m != None)
            m.OnSaveBookTaken(self);
    }
    Super.OnSaveGame();
}

// The partner took this book: it goes away here as well, without saving
// (the partner's game already asked this game to save).
function TakenByPartner()
{
    if (!bActive)
        return;
    bActive = False;
    if (bSaveOnce)
    {
        Destroy();
        return;
    }
    fWaitTime = Default.fWaitTime;
    Opacity = 0.0;
}

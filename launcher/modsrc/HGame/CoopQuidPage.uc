//================================================================================
// CoopQuidPage - injected into the Quidditch board's page. Both players read it
// together (HP2CoopExt.CoopExtBoard); this page only passes its events on.
//================================================================================

class CoopQuidPage injects FEQuidPage;

function CoopExt CoopExtension()
{
    local harry h;

    h = harry(Root.Console.Viewport.Actor);
    if (h == None || h.GetCoop() == None)
        return None;
    return h.GetCoop().GetExt();
}

function Tick(float Delta)
{
    Super.Tick(Delta);
    if (CoopExtension() != None)
        CoopExtension().BoardTick(self, Delta);
}

function AfterPaint(Canvas Canvas, float X, float Y)
{
    Super.AfterPaint(Canvas, X, Y);
    if (CoopExtension() != None)
        CoopExtension().BoardPaint(self, Canvas);
}

function Notify(UWindowDialogControl C, byte E)
{
    // (first: the click may close this page and load the match)
    if (E == DE_Click && CoopExtension() != None)
        CoopExtension().BoardClick(self, C);
    Super.Notify(C, E);
}

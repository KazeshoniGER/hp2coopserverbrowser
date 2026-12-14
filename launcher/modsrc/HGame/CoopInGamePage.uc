//================================================================================
// CoopInGamePage - injected into the in-game (ESC) menu. Our buttons
// ("Unstuck", "To <partner>") are made and run by HP2CoopExt.u (CoopExtMenu);
// this page only keeps them and passes its events on.
//================================================================================

class CoopInGamePage injects FEInGamePage;

var HGameButton CoopButton[4];   // created and used by HP2CoopExt

function CoopExt CoopExtension()
{
    local harry h;
    local CoopManager m;

    h = harry(Root.Console.Viewport.Actor);
    if (h == None)
        return None;
    m = h.GetCoop();
    if (m == None)
        return None;
    return m.GetExt();
}

function Tick(float Delta)
{
    local CoopExt cx;

    Super.Tick(Delta);
    cx = CoopExtension();
    if (cx != None)
        cx.MenuTick(self, Delta);
}

function BeforePaint(Canvas C, float X, float Y)
{
    local CoopExt cx;
    local int i;

    cx = CoopExtension();
    if (cx != None)
        cx.MenuBeforePaint(self);
    else
        for (i = 0; i < 4; i++)
            if (CoopButton[i] != None)
                CoopButton[i].HideWindow();
    Super.BeforePaint(C, X, Y);
}

function PaintCountText(Canvas Canvas, float fScaleFactor)
{
    local CoopExt cx;

    Super.PaintCountText(Canvas, fScaleFactor);
    cx = CoopExtension();
    if (cx != None)
        cx.MenuPaintCount(self, Canvas, fScaleFactor);
}

// Events for the extension: 1 = click, 2 = mouse enter, 3 = mouse leave.
function Notify(UWindowDialogControl C, byte E)
{
    local CoopExt cx;
    local int k;

    if (E == DE_Click)
        k = 1;
    else if (E == DE_MouseEnter)
        k = 2;
    else if (E == DE_MouseLeave)
        k = 3;
    cx = CoopExtension();
    if (k > 0 && cx != None && cx.MenuNotify(self, C, k))
        return;
    Super.Notify(C, E);
}

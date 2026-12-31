//================================================================================
// CoopExtMouse - lies invisibly over the menu book and draws the partner's
// mouse there (CoopExtPages). The book keeps this window over level changes, so
// it holds nothing of a level itself.
//================================================================================

class CoopExtMouse extends UWindowWindow;

function CoopExtPages Pages()
{
    local harry h;

    h = harry(Root.Console.Viewport.Actor);
    if (h == None || h.GetCoop() == None || CoopExtMain(h.GetCoop().GetExt()) == None)
        return None;
    return CoopExtMain(h.GetCoop().GetExt()).Pages;
}

// Every click and movement is for the page below.
function bool CheckMousePassThrough(float X, float Y)
{
    return true;
}

function Tick(float Delta)
{
    WinWidth = ParentWindow.WinWidth;
    WinHeight = ParentWindow.WinHeight;
    if (Pages() != None)
        Pages().MouseTick(Delta);
}

function Paint(Canvas C, float X, float Y)
{
    if (Pages() != None)
        Pages().MousePaint(self, C);
}

defaultproperties
{
    bAlwaysOnTop=True
    bTransient=True
}

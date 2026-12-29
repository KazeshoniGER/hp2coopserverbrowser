//================================================================================
// CoopExtBoard - the Quidditch board, read together.
//
// Who walks up to the board opens its page; the common pause then opens the same
// page for the partner instead of the ESC menu. Each sees the other's mouse and
// what the other clicks. Either may start a match; a guest's click counts as
// agreed while the host reads the board, too.
//
// QB|1, QB|0      our board is open / closed
// QBC|match       we clicked this match (0..5)
// QBM|match|x|y   our mouse: over this match's box (x, y in thousandths of it),
//                 or match -1 (thousandths of the page)
//================================================================================

class CoopExtBoard extends Object;

const SEND_EVERY = 0.08;
const CLICK_SHOWN = 2.5;
const MARK = 3.0;             // the frame round a clicked match

var CoopManager Mgr;
var bool bOurs, bTheirs;
var bool bMouse;              // theirs is known
var int AtMatch, AtX, AtY;
var float DrawX, DrawY;
var bool bDrawn;
var float SendIn, ClickLeft;
var int ClickMatch;
var string Sent;

function Init(CoopManager m)
{
    Mgr = m;
}

function LinkReset()
{
    bOurs = false;
    bTheirs = false;
    bMouse = false;
    ClickLeft = 0;
}

function FEBook Book()
{
    return CoopExtMain(Mgr.Ext).Session.Book();
}

// The board's page, opened at the board (from the ESC menu it only shows).
function bool Reading()
{
    local FEBook b;

    b = Book();
    return b != None && b.bIsOpen && b.curPage != None && b.curPage == b.QuidPage && b.prevPage != b.InGamePage;
}

// Every frame, before the common pause is asked for: the partner knows which
// page to open.
function Watch()
{
    local bool b;

    b = Mgr.bConnected && Mgr.RemoteMap == Mgr.MapName() && Reading();
    if (b == bOurs)
        return;
    bOurs = b;
    Sent = "";
    SendIn = 0;
    bDrawn = false;
    Mgr.SendPeer("QB|"$int(b));
}

function bool PeerMessage(out string parts[24], int n)
{
    if (parts[2] == "QB")
    {
        if (n < 4)
            return true;
        bTheirs = parts[3] == "1" && Mgr.RemoteMap == Mgr.MapName();
        bMouse = false;
        bDrawn = false;
        ClickLeft = 0;
        return true;
    }
    if (parts[2] == "QBM")
    {
        if (n < 6 || !bTheirs)
            return true;
        AtMatch = Clamp(int(parts[3]), -1, 5);
        AtX = Clamp(int(parts[4]), 0, 1000);
        AtY = Clamp(int(parts[5]), 0, 1000);
        bMouse = true;
        return true;
    }
    if (parts[2] == "QBC")
    {
        if (n < 4 || !bTheirs || Mgr.Player == None || !Mgr.MayPeerSay())
            return true;
        ClickMatch = Clamp(int(parts[3]), 0, 5);
        ClickLeft = CLICK_SHOWN;
        Mgr.LogMsg("board: "$Mgr.RemoteName$" clicked match "$ClickMatch);
        if (bOurs && !Mgr.Player.quidGameResults[ClickMatch].bLocked)
            CoopExtMain(Mgr.Ext).Session.AgreeTo("Quidditch");
        return true;
    }
    return false;
}

function Click(FEQuidPage P, UWindowDialogControl C)
{
    local int i;

    if (!bOurs)
        return;
    for (i = 0; i < 6; i++)
        if (P.startGameButtons[i] == C)
            Mgr.SendPeer("QBC|"$i);
}

function Tick(FEQuidPage P, float dt)
{
    local float x, y, f;
    local int i, m;
    local string s;
    local HGameButton b;

    ClickLeft = FMax(0, ClickLeft - dt);
    if (bTheirs && bMouse)
    {
        Spot(P, x, y);
        f = FMin(1, dt * 18);
        if (!bDrawn)
            f = 1;
        bDrawn = true;
        DrawX += (x - DrawX) * f;
        DrawY += (y - DrawY) * f;
    }
    SendIn -= dt;
    if (!bOurs || !bTheirs || SendIn > 0)
        return;
    SendIn = SEND_EVERY;
    P.GetMouseXY(x, y);
    m = -1;
    for (i = 0; i < 6; i++)
    {
        b = P.startGameButtons[i];
        if (b != None && x >= b.WinLeft && x < b.WinLeft + b.WinWidth && y >= b.WinTop && y < b.WinTop + b.WinHeight)
        {
            m = i;
            x = (x - b.WinLeft) / b.WinWidth;
            y = (y - b.WinTop) / b.WinHeight;
            break;
        }
    }
    if (m < 0)
    {
        x /= FMax(1, P.WinWidth);
        y /= FMax(1, P.WinHeight);
    }
    s = "QBM|"$m$"|"$Clamp(int(x * 1000), 0, 1000)$"|"$Clamp(int(y * 1000), 0, 1000);
    if (s == Sent)
        return;
    Sent = s;
    Mgr.SendPeer(s);
}

// Where their mouse is on our page.
function Spot(FEQuidPage P, out float x, out float y)
{
    local HGameButton b;

    if (AtMatch >= 0)
        b = P.startGameButtons[AtMatch];
    if (b != None)
    {
        x = b.WinLeft + b.WinWidth * AtX / 1000;
        y = b.WinTop + b.WinHeight * AtY / 1000;
        return;
    }
    x = P.WinWidth * AtX / 1000;
    y = P.WinHeight * AtY / 1000;
}

function Paint(FEQuidPage P, Canvas C)
{
    local float w, h, k;
    local Color old;
    local byte st;
    local Font f;
    local HGameButton b;
    local Texture t;
    local string m;

    if (!bOurs || !bTheirs)
        return;
    old = C.DrawColor;
    st = C.Style;
    f = C.Font;
    C.Font = P.Root.Fonts[4];
    if (ClickLeft > 0)
    {
        b = P.startGameButtons[ClickMatch];
        Gold(C);
        t = Texture'UWindow.WhiteTexture';
        P.DrawStretchedTexture(C, b.WinLeft, b.WinTop, b.WinWidth, MARK, t);
        P.DrawStretchedTexture(C, b.WinLeft, b.WinTop + b.WinHeight - MARK, b.WinWidth, MARK, t);
        P.DrawStretchedTexture(C, b.WinLeft, b.WinTop, MARK, b.WinHeight, t);
        P.DrawStretchedTexture(C, b.WinLeft + b.WinWidth - MARK, b.WinTop, MARK, b.WinHeight, t);
        m = Mgr.RemoteName$": "$P.matchLabel[ClickMatch].Text;
    }
    else
        m = Mgr.RemoteName;
    if (bMouse && bDrawn)
    {
        t = P.Root.NormalCursor.Tex;
        Gold(C);
        C.Style = 2;
        if (t != None)
        {
            // (as large as the real one: the page has its own units)
            k = P.Root.WinWidth / FMax(1, C.SizeX);
            w = t.USize * k;
            h = t.VSize * k;
            P.DrawStretchedTexture(C, DrawX - P.Root.NormalCursor.HotX * k, DrawY - P.Root.NormalCursor.HotY * k, w, h, t);
        }
        C.Style = 1;
        P.TextSize(C, m, w, h);
        Label(P, C, FMin(DrawX + 18, P.WinWidth - w - 4), FMin(DrawY + 18, P.WinHeight - h - 4), m);
    }
    C.DrawColor = old;
    C.Style = st;
    C.Font = f;
}

function Gold(Canvas C)
{
    C.DrawColor.R = 255;
    C.DrawColor.G = 200;
    C.DrawColor.B = 60;
}

function Label(FEQuidPage P, Canvas C, float x, float y, string s)
{
    C.DrawColor.R = 0;
    C.DrawColor.G = 0;
    C.DrawColor.B = 0;
    P.ClipText(C, x + 1, y + 1, s);
    Gold(C);
    P.ClipText(C, x, y, s);
}

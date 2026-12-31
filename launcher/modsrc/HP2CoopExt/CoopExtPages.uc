//================================================================================
// CoopExtPages - the menu, read together.
//
// During the common pause both players read the same page: the ESC menu, the
// card book, the map, Quidditch, duels, house points or challenges. Who turns to
// another one takes the partner along. Options and credits are everybody's own:
// who comes back from there joins the page the other reads. Each sees the
// other's mouse.
//
// BK|seq|page|a|b|c        the page we turned to, and what it shows (card book:
//                          kind, page, card; map: floor). The guest counts seq
//                          up; the host names the last one it has seen, so an
//                          answer to an older page never turns ours back.
// BM|page|control|x|y|u|v  our mouse: x, y in thousandths of the control it is
//                          over, u, v in thousandths of the page (PG_SHOP: no
//                          page but the bar of a sale, see CoopExtShop)
//================================================================================

class CoopExtPages extends Object;

const PG_NONE = 0;            // closed, or a page of our own
const PG_MENU = 1;
const PG_FOLIO = 2;
const PG_MAP = 3;
const PG_QUID = 4;
const PG_DUEL = 5;
const PG_POINTS = 6;
const PG_CHALLENGES = 7;
const PG_BOARD = 8;           // the Quidditch board itself (CoopExtBoard opens it)

const PG_SHOP = 9;

const OUR_BUTTON = 200;       // the mod's buttons in the ESC menu
const BUTTON_ME = 204;        // ... who plays: we (CoopExtMenu.BTN_ME)
const BUTTON_PARTNER = 205;   // ... or the partner
const CONTROLS_MAX = 150;
const SEND_EVERY = 0.08;
const TURN_REST = 0.25;

struct PageView
{
    var int Page, A, B, C;
};

var CoopManager Mgr;
var PageView Common;          // what both read
var PageView Was;             // our page the last time we looked
var bool bWasOpen;
var int Seq;                  // guest: our last one; host: the last one seen
var float TurnIn;
var bool bAnswer;             // host: the guest turned a page

var int MousePage, AtControl, AtX, AtY, AtU, AtV;
var float DrawX, DrawY;
var bool bDrawn;
var float SendIn;
var float AgainIn;            // the mouse once more, also at rest: a loss is made good
var string Sent;

function Init(CoopManager m)
{
    Mgr = m;
}

function LinkReset()
{
    Common.Page = PG_NONE;
    Was.Page = PG_NONE;
    Seq = 0;
    MousePage = PG_NONE;
    bDrawn = false;
    Sent = "";
}

function FEBook Book()
{
    return CoopExtMain(Mgr.Ext).Session.Book();
}

function bool Together()
{
    return Mgr.bConnected && Mgr.RemoteMap == Mgr.MapName();
}

// The common pause is over.
function Shut()
{
    Common.Page = PG_NONE;
}

function int PageNumber()
{
    local FEBook b;

    b = Book();
    if (b == None || !b.bIsOpen || b.curPage == None)
        return PG_NONE;
    if (b.curPage == b.InGamePage)
        return PG_MENU;
    if (b.curPage == b.FolioPage)
        return PG_FOLIO;
    if (b.curPage == b.MapPage)
        return PG_MAP;
    if (b.curPage == b.QuidPage)
    {
        if (CoopExtMain(Mgr.Ext).Board.Reading())
            return PG_BOARD;
        return PG_QUID;
    }
    if (b.curPage == b.DuelPage)
        return PG_DUEL;
    if (b.curPage == b.HousepointsPage)
        return PG_POINTS;
    if (b.curPage == b.ChallengesPage)
        return PG_CHALLENGES;
    return PG_NONE;
}

// A page both turn to together.
function bool SharedPage()
{
    local int p;

    p = PageNumber();
    return p != PG_NONE && p != PG_BOARD;
}

function PageView Look()
{
    local PageView v;
    local FEBook b;

    v.Page = PageNumber();
    b = Book();
    if (v.Page == PG_FOLIO)
    {
        v.A = int(FEFolioPage(b.FolioPage).CurrCardGroup);
        v.B = FEFolioPage(b.FolioPage).nCurrPage;
        v.C = FEFolioPage(b.FolioPage).nCurrItemOnPage;
    }
    else if (v.Page == PG_MAP)
        v.A = FEMapPage(b.MapPage).nCurrPage;
    else if (v.Page == PG_BOARD)
        v.Page = PG_NONE;
    return v;
}

function bool Same(PageView v, PageView w)
{
    return v.Page == w.Page && v.A == w.A && v.B == w.B && v.C == w.C;
}

// Every frame, also while the game stands still. bGiven: the menu opened
// because the partner opened theirs.
function Watch(bool bGiven)
{
    local PageView v;
    local FEBook b;

    if (bAnswer && Common.Page != PG_NONE && Together())
        SendPage();
    bAnswer = false;
    b = Book();
    if (b == None || !b.bIsOpen)
    {
        if (bWasOpen)
        {
            Common.Page = PG_NONE;
            Was.Page = PG_NONE;
            bDrawn = false;
            Sent = "";
        }
        bWasOpen = false;
        return;
    }
    if (!Together())
        return;
    if (b.FindChildWindow(class'CoopExtMouse') == None)
        b.CreateWindow(class'CoopExtMouse', 0, 0, b.WinWidth, b.WinHeight);
    v = Look();
    if (v.Page != PG_NONE && !Same(v, Common))
    {
        // (back from a page of our own, or the partner opened it: we join them)
        if (Common.Page != PG_NONE && (Same(v, Was) || (Was.Page == PG_NONE && (bWasOpen || bGiven))))
        {
            // (never under an open question)
            if (b.Root.ModalWindow == None && TurnIn <= 0)
            {
                TurnIn = TURN_REST;
                TurnTo(Common);
            }
            v = Look();
        }
        else
        {
            Common = v;
            if (!Mgr.bIsHost)
                Seq++;
            SendPage();
        }
    }
    Was = v;
    bWasOpen = true;
}

function SendPage()
{
    Mgr.SendPeer("BK|"$Seq$"|"$Common.Page$"|"$Common.A$"|"$Common.B$"|"$Common.C);
}

// The card book's pages of bronze, silver and gold cards.
function int FolioPages(int group)
{
    if (group == 0)
        return 5;
    if (group == 1)
        return 4;
    return 1;
}

function TurnTo(PageView v)
{
    local FEBook b;
    local FEFolioPage f;
    local FEMapPage m;
    local baseFEPage p;

    b = Book();
    switch (v.Page)
    {
        case PG_MENU: p = b.InGamePage; break;
        case PG_FOLIO: p = b.FolioPage; break;
        case PG_MAP: p = b.MapPage; break;
        case PG_QUID: p = b.QuidPage; break;
        case PG_DUEL: p = b.DuelPage; break;
        case PG_POINTS: p = b.HousepointsPage; break;
        case PG_CHALLENGES: p = b.ChallengesPage; break;
    }
    if (p == None || (v.Page == PG_MAP && b.bDisableMap))
        return;
    if (b.curPage != p)
    {
        b.ChangePage(p);
        // (back leads to the menu; a duel or match starts only where it was
        // opened at its own board)
        if (v.Page != PG_MENU)
            b.prevPage = b.InGamePage;
        bDrawn = false;
    }
    if (v.Page == PG_FOLIO)
    {
        f = FEFolioPage(p);
        switch (v.A)
        {
            case 0: f.CurrCardGroup = f.ECardGroup.CardGroup_Bronze; break;
            case 1: f.CurrCardGroup = f.ECardGroup.CardGroup_Silver; break;
            default: f.CurrCardGroup = f.ECardGroup.CardGroup_Gold; break;
        }
        f.nCurrNumPages = FolioPages(v.A);
        f.nCurrPage = v.B;
        f.nCurrItemOnPage = v.C;
        f.UpdateDisplayDetails();
    }
    else if (v.Page == PG_MAP)
    {
        m = FEMapPage(p);
        m.nCurrPage = v.A;
        m.UpdateDisplayDetails();
    }
}

function bool PeerMessage(out string parts[24], int n)
{
    local PageView v;
    local int q;

    if (parts[2] == "BM")
    {
        if (n < 9)
            return true;
        if (int(parts[3]) == PG_SHOP)
        {
            CoopExtMain(Mgr.Ext).Shop.PeerMouse(int(parts[7]), int(parts[8]));
            return true;
        }
        MousePage = Clamp(int(parts[3]), PG_NONE, PG_BOARD);
        AtControl = Clamp(int(parts[4]), -1, OUR_BUTTON + 7);
        // "I play" over there is "the partner plays" here
        if (AtControl == BUTTON_ME)
            AtControl = BUTTON_PARTNER;
        else if (AtControl == BUTTON_PARTNER)
            AtControl = BUTTON_ME;
        AtX = Clamp(int(parts[5]), 0, 1000);
        AtY = Clamp(int(parts[6]), 0, 1000);
        AtU = Clamp(int(parts[7]), 0, 1000);
        AtV = Clamp(int(parts[8]), 0, 1000);
        return true;
    }
    if (parts[2] != "BK")
        return false;
    if (n < 8 || !Together())
        return true;
    q = Max(0, int(parts[3]));
    // (an answer to an older page of ours: the newer one is on its way)
    if (!Mgr.bIsHost && q != 0 && q != Seq)
        return true;
    v.Page = Clamp(int(parts[4]), PG_MENU, PG_CHALLENGES);
    if (v.Page == PG_FOLIO)
    {
        v.A = Clamp(int(parts[5]), 0, 2);
        v.B = Clamp(int(parts[6]), 0, FolioPages(v.A) - 1);
        v.C = Clamp(int(parts[7]), 0, 11);
    }
    else if (v.Page == PG_MAP)
        v.A = Clamp(int(parts[5]), 0, 3);
    Common = v;
    if (Mgr.bIsHost)
    {
        Seq = q;
        bAnswer = true;
    }
    return true;
}

// ---------------------------------------------------------------------------
// The mouse.
// ---------------------------------------------------------------------------

// The page's control with this number: the page makes them in the same order in
// both games; the mod's own buttons come later, not always in the same order.
function UWindowDialogControl Control(baseFEPage p, int i)
{
    local UWindowDialogControl c;

    if (i >= OUR_BUTTON)
    {
        if (FEInGamePage(p) == None)
            return None;
        return FEInGamePage(p).CoopButton[Min(i - OUR_BUTTON, 7)];
    }
    if (i < 0 || p.TabLast == None)
        return None;
    c = p.TabLast.TabNext;
    while (i > 0 && c != p.TabLast)
    {
        c = c.TabNext;
        i--;
    }
    if (i > 0)
        return None;
    return c;
}

function bool Over(UWindowDialogControl c, float x, float y)
{
    return c != None && c.bWindowVisible && c.WinWidth >= 1 && c.WinHeight >= 1
        && x >= c.WinLeft && x < c.WinLeft + c.WinWidth && y >= c.WinTop && y < c.WinTop + c.WinHeight;
}

// The smallest control under this point of the page, -1: none.
function int ControlAt(baseFEPage p, float x, float y)
{
    local UWindowDialogControl c;
    local FEInGamePage g;
    local int i, best;
    local float size;

    best = -1;
    g = FEInGamePage(p);
    if (g != None)
        for (i = 0; i < 8; i++)
            if (Over(g.CoopButton[i], x, y))
                return OUR_BUTTON + i;
    if (p.TabLast == None)
        return best;
    c = p.TabLast.TabNext;
    for (i = 0; i < CONTROLS_MAX; i++)
    {
        if (Over(c, x, y) && (best < 0 || c.WinWidth * c.WinHeight < size))
        {
            best = i;
            size = c.WinWidth * c.WinHeight;
        }
        if (c == p.TabLast)
            break;
        c = c.TabNext;
    }
    return best;
}

// They read the page we read: their mouse shows.
function bool MouseShows()
{
    return Together() && MousePage != PG_NONE && MousePage == PageNumber();
}

function MouseTick(float dt)
{
    local baseFEPage p;
    local UWindowDialogControl c;
    local float x, y, u, v, f;
    local int i, page;
    local string s;

    TurnIn = FMax(0, TurnIn - dt);
    if (Book() == None || Book().curPage == None || !Together())
        return;
    p = Book().curPage;
    if (MouseShows())
    {
        c = Control(p, AtControl);
        if (c != None && c.bWindowVisible)
        {
            x = c.WinLeft + c.WinWidth * AtX / 1000;
            y = c.WinTop + c.WinHeight * AtY / 1000;
        }
        else
        {
            x = p.WinWidth * AtU / 1000;
            y = p.WinHeight * AtV / 1000;
        }
        f = FMin(1, dt * 18);
        if (!bDrawn)
            f = 1;
        bDrawn = true;
        DrawX += (x - DrawX) * f;
        DrawY += (y - DrawY) * f;
    }
    else
        bDrawn = false;
    SendIn -= dt;
    if (SendIn > 0)
        return;
    SendIn = SEND_EVERY;
    page = PageNumber();
    s = "BM|"$page$"|-1|0|0|0|0";
    if (page != PG_NONE)
    {
        p.GetMouseXY(x, y);
        u = x / FMax(1, p.WinWidth);
        v = y / FMax(1, p.WinHeight);
        i = ControlAt(p, x, y);
        c = Control(p, i);
        if (c != None)
        {
            x = (x - c.WinLeft) / c.WinWidth;
            y = (y - c.WinTop) / c.WinHeight;
        }
        else
        {
            x = 0;
            y = 0;
        }
        s = "BM|"$page$"|"$i$"|"$Share(x)$"|"$Share(y)$"|"$Share(u)$"|"$Share(v);
    }
    AgainIn -= SEND_EVERY;
    if (s == Sent && AgainIn > 0)
        return;
    AgainIn = 1;
    Sent = s;
    Mgr.SendPeer(s);
}

function int Share(float f)
{
    return Clamp(int(f * 1000), 0, 1000);
}

function MousePaint(CoopExtMouse W, Canvas C)
{
    local float x, y, tw, th, k;
    local Color old;
    local byte st;
    local Font f;
    local Texture t;
    local string m;

    old = C.DrawColor;
    st = C.Style;
    f = C.Font;
    C.Font = W.Root.Fonts[4];
    C.Style = 1;
    if (PageNumber() == PG_MENU)
        CoopExtMain(Mgr.Ext).Menu.PaintPicks(FEInGamePage(Book().curPage), W, C);
    if (!bDrawn || !MouseShows())
    {
        C.DrawColor = old;
        C.Style = st;
        C.Font = f;
        return;
    }
    x = DrawX + Book().curPage.WinLeft;
    y = DrawY + Book().curPage.WinTop;
    m = Mgr.RemoteName;
    if (MousePage == PG_BOARD)
        m = m$CoopExtMain(Mgr.Ext).Board.ClickNote();
    t = W.Root.NormalCursor.Tex;
    Gold(C);
    C.Style = 2;
    if (t != None)
    {
        // (as large as the real one: the page has its own units)
        k = W.Root.WinWidth / FMax(1, C.SizeX);
        W.DrawStretchedTexture(C, x - W.Root.NormalCursor.HotX * k, y - W.Root.NormalCursor.HotY * k, t.USize * k, t.VSize * k, t);
    }
    C.Style = 1;
    W.TextSize(C, m, tw, th);
    x = FMin(x + 18, W.WinWidth - tw - 4);
    y = FMin(y + 18, W.WinHeight - th - 4);
    Label(W, C, m, x, y);
    C.DrawColor = old;
    C.Style = st;
    C.Font = f;
}

function Label(CoopExtMouse W, Canvas C, string s, float x, float y)
{
    C.DrawColor.R = 0;
    C.DrawColor.G = 0;
    C.DrawColor.B = 0;
    W.ClipText(C, x + 1, y + 1, s);
    Gold(C);
    W.ClipText(C, x, y, s);
}

function Gold(Canvas C)
{
    C.DrawColor.R = 255;
    C.DrawColor.G = 200;
    C.DrawColor.B = 60;
}

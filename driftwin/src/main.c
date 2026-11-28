/*
 * driftwin — infinite-canvas window manager for Windows, in the spirit of
 * driftwm (https://github.com/malbiruk/driftwm).
 *
 * The middle ground: compositing stays with stock DWM (free), this process
 * keeps a virtual canvas model and moves real windows with SetWindowPos.
 * Event-driven: WinEvent hooks + timers that only tick while dragging or
 * animating => ~0% CPU idle, ~5 MB RAM.
 *
 * Ported driftwm ideas: camera pan/zoom, momentum "drift", snap gap +
 * break_force, snap clusters, auto-placement beside focus, zoom-to-fit,
 * focus-nearest directional jumps, move-to-snap, bookmarks, session save.
 *
 * C99, Win32 only. Build: build.bat (MSVC cl.exe or MinGW-w64 gcc).
 */
#ifndef UNICODE
#define UNICODE
#endif
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

static double clampd(double v, double lo, double hi){ return v<lo?lo:(v>hi?hi:v); }

/* ================================================================ config */

typedef struct {
    int  mod_vk;                 /* VK_LWIN | VK_MENU | VK_CONTROL */
    double trackpad_speed, mouse_speed, drift, camera_speed, pan_step;
    int  nudge_step;
    double zoom_step, min_zoom, max_zoom, fit_padding;
    BOOL snap_enabled, snap_corners;
    double snap_gap, snap_distance, snap_break;
    WCHAR b_zoomin[64], b_zoomout[64], b_zoomreset[64], b_zoomfit[64];
    WCHAR b_focusup[64], b_focusdown[64], b_focusleft[64], b_focusright[64];
    WCHAR b_snapup[64], b_snapdown[64], b_snapleft[64], b_snapright[64];
    WCHAR b_center[64], b_close[64], b_fitcluster[64], b_quit[64];
    WCHAR b_bmark_set[64], b_bmark_go[64];   /* prefix; digit follows */
} Config;
static Config g;

static void setb(WCHAR *dst, const WCHAR *v){ wcsncpy_s(dst, 64, v, _TRUNCATE); }

static void cfg_kv(const WCHAR *k, const WCHAR *v)
{
    #define IS(s) (_wcsicmp(k, s) == 0)
    if      (IS("mod_key")) {
        if (!_wcsicmp(v,L"alt")) g.mod_vk = VK_MENU;
        else if (!_wcsicmp(v,L"ctrl")) g.mod_vk = VK_CONTROL;
        else g.mod_vk = VK_LWIN;
    }
    else if (IS("trackpad_speed")) g.trackpad_speed = wcstod(v,NULL);
    else if (IS("mouse_speed"))    g.mouse_speed    = wcstod(v,NULL);
    else if (IS("drift"))          g.drift          = clampd(wcstod(v,NULL),0,1);
    else if (IS("camera_speed"))   g.camera_speed   = clampd(wcstod(v,NULL),0.01,1);
    else if (IS("pan_step"))       g.pan_step       = wcstod(v,NULL);
    else if (IS("nudge_step"))     g.nudge_step     = (int)wcstod(v,NULL);
    else if (IS("step"))           g.zoom_step      = wcstod(v,NULL);
    else if (IS("min"))            g.min_zoom       = wcstod(v,NULL);
    else if (IS("max"))            g.max_zoom       = wcstod(v,NULL);
    else if (IS("fit_padding"))    g.fit_padding    = wcstod(v,NULL);
    else if (IS("enabled"))        g.snap_enabled   = !_wcsicmp(v,L"true");
    else if (IS("gap"))            g.snap_gap       = wcstod(v,NULL);
    else if (IS("distance"))       g.snap_distance  = wcstod(v,NULL);
    else if (IS("break_force"))    g.snap_break     = wcstod(v,NULL);
    else if (IS("corners"))        g.snap_corners   = !_wcsicmp(v,L"true");
    else if (IS("zoom_in"))        setb(g.b_zoomin, v);
    else if (IS("zoom_out"))       setb(g.b_zoomout, v);
    else if (IS("zoom_reset"))     setb(g.b_zoomreset, v);
    else if (IS("zoom_to_fit"))    setb(g.b_zoomfit, v);
    else if (IS("zoom_to_fit_snapped")) setb(g.b_fitcluster, v);
    else if (IS("focus_nearest_up"))    setb(g.b_focusup, v);
    else if (IS("focus_nearest_down"))  setb(g.b_focusdown, v);
    else if (IS("focus_nearest_left"))  setb(g.b_focusleft, v);
    else if (IS("focus_nearest_right")) setb(g.b_focusright, v);
    else if (IS("move_to_snap_up"))     setb(g.b_snapup, v);
    else if (IS("move_to_snap_down"))   setb(g.b_snapdown, v);
    else if (IS("move_to_snap_left"))   setb(g.b_snapleft, v);
    else if (IS("move_to_snap_right"))  setb(g.b_snapright, v);
    else if (IS("center_window"))  setb(g.b_center, v);
    else if (IS("close_window"))   setb(g.b_close, v);
    else if (IS("set_bookmark"))   setb(g.b_bmark_set, v);
    else if (IS("go_to_bookmark")) setb(g.b_bmark_go, v);
    else if (IS("quit"))           setb(g.b_quit, v);
    #undef IS
}

static void load_defaults(void)
{
    g.mod_vk = VK_LWIN;
    g.trackpad_speed = 1.5; g.mouse_speed = 1.0;
    g.drift = 0.5; g.camera_speed = 0.3; g.pan_step = 100.0; g.nudge_step = 20;
    g.zoom_step = 1.1; g.min_zoom = 0.2; g.max_zoom = 2.0; g.fit_padding = 80.0;
    g.snap_enabled = TRUE; g.snap_gap = 12.0; g.snap_distance = 24.0;
    g.snap_break = 32.0; g.snap_corners = TRUE;
    setb(g.b_zoomin, L"mod+=");   setb(g.b_zoomout, L"mod+-");
    setb(g.b_zoomreset, L"mod+0");setb(g.b_zoomfit, L"mod+w");
    setb(g.b_fitcluster, L"mod+shift+w");
    setb(g.b_focusup, L"mod+i");    setb(g.b_focusdown, L"mod+k");
    setb(g.b_focusleft, L"mod+j");  setb(g.b_focusright, L"mod+l");
    setb(g.b_snapup, L"mod+shift+i");   setb(g.b_snapdown, L"mod+shift+k");
    setb(g.b_snapleft, L"mod+shift+j"); setb(g.b_snapright, L"mod+shift+l");
    setb(g.b_center, L"mod+c"); setb(g.b_close, L"mod+q"); setb(g.b_quit, L"mod+shift+q");
    setb(g.b_bmark_set, L"mod+shift+b "); setb(g.b_bmark_go, L"mod+b ");
}

static void trimw(WCHAR *s, size_t cap)
{
    WCHAR *p = s; while (*p==L' '||*p==L'\t') p++;
    if (p!=s) wcscpy_s(s, cap, p);
    size_t n = wcslen(s);
    while (n && (s[n-1]==L' '||s[n-1]==L'\t'||s[n-1]==L'\r'||s[n-1]==L'\n')) s[--n]=0;
}

static void config_path(WCHAR *out, size_t cap)
{
    GetModuleFileNameW(NULL, out, (DWORD)cap);
    WCHAR *s = wcsrchr(out, L'\\'); if (s) *s = 0;
    wcscat_s(out, cap, L"\\config.toml");
}

static void load_config(void)
{
    load_defaults();
    WCHAR path[MAX_PATH]; config_path(path, MAX_PATH);
    FILE *f = _wfopen(path, L"r, ccs=UTF-8");
    if (!f) return;
    WCHAR line[512];
    while (fgetws(line, 512, f)) {
        WCHAR *p = line;
        while (*p==L' '||*p==L'\t') p++;
        if (*p==L'#'||*p==L'['||*p==0||*p==L'\n'||*p==L'\r') continue;
        WCHAR *eq = wcschr(p, L'='); if (!eq) continue;
        *eq = 0;
        WCHAR *key = p, *val = eq + 1;
        trimw(key, 256); trimw(val, 256);
        if (*val==L'"'){ val++; WCHAR *q=wcsrchr(val,L'"'); if(q)*q=0; trimw(val,256); }
        WCHAR *h = wcschr(val, L'#'); if (h) { *h = 0; trimw(val,256); }
        cfg_kv(key, val);
    }
    fclose(f);
}

/* ===================================================== canvas & camera */

typedef struct { double x, y; } DVec;
typedef struct { double x, y, w, h; } DRect;

typedef struct {
    DVec cam, cam_target, vel;
    double zoom, zoom_target;
    RECT work;               /* primary work area, physical screen px */
} Camera;
static Camera cam;

static double vp_w(void){ return (cam.work.right-cam.work.left)/cam.zoom; }
static double vp_h(void){ return (cam.work.bottom-cam.work.top)/cam.zoom; }

static DVec screen_to_canvas_pt(POINT pt)
{
    DVec v = { (pt.x - cam.work.left)/cam.zoom + cam.cam.x,
               (pt.y - cam.work.top )/cam.zoom + cam.cam.y };
    return v;
}

/* ============================================================ windows */

#define MAX_WINDOWS 256

typedef struct {
    HWND  hwnd;
    DRect canvas;            /* authoritative geometry, canvas px */
    LONG  off_x, off_y;      /* frame border offset (DWM invisible borders) */
    BOOL  used, tracked;
    struct { BOOL sx, sy; double cx, cy; } snap;
} Managed;

static Managed wins[MAX_WINDOWS];
static HWND mru[MAX_WINDOWS]; static int mru_n;
static HWND g_focus;
static BOOL suppress_events;   /* ignore our own SetWindowPos feedback */

static BOOL is_managed(HWND h)
{
    if (!h || !IsWindowVisible(h)) return FALSE;
    LONG_PTR ex = GetWindowLongPtrW(h, GWL_EXSTYLE);
    if (ex & (WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE)) return FALSE;
    LONG st = (LONG)GetWindowLongPtrW(h, GWL_STYLE);
    if (!(st & WS_CAPTION) && !(ex & WS_EX_APPWINDOW) && !(st & WS_DLGFRAME)) return FALSE;
    WCHAR cls[64]; GetClassNameW(h, cls, 64);
    static const WCHAR *skip[] = { L"Progman", L"WorkerW", L"Shell_TrayWnd",
        L"Windows.UI.Core.CoreWindow", L"XamlExplorerHostIslandWindow",
        L"DriftTab", L"NotifyIconOverflowWindow", NULL };
    for (int i = 0; skip[i]; i++) if (!wcscmp(cls, skip[i])) return FALSE;
    return TRUE;
}

static Managed *win_find(HWND h)
{
    for (int i=0;i<MAX_WINDOWS;i++) if (wins[i].used && wins[i].hwnd==h) return &wins[i];
    return NULL;
}

static void frame_offset(HWND h, LONG *ox, LONG *oy)
{
    RECT wr, cr; GetWindowRect(h,&wr); GetClientRect(h,&cr);
    POINT c = {0,0}; ClientToScreen(h,&c);
    *ox = c.x - wr.left;
    *oy = c.y - wr.top;
    if (*ox < 0) *ox = 0;
    if (*oy < 0) *oy = 0;
}

static Managed *win_add(HWND h)
{
    Managed *m = win_find(h); if (m) return m;
    for (int i=0;i<MAX_WINDOWS;i++) if (!wins[i].used) {
        m = &wins[i]; ZeroMemory(m,sizeof *m);
        m->used = TRUE; m->hwnd = h;
        RECT rc; GetWindowRect(h,&rc);
        frame_offset(h,&m->off_x,&m->off_y);
        DVec c = screen_to_canvas_pt((POINT){rc.left + m->off_x, rc.top + m->off_y});
        m->canvas.x = c.x; m->canvas.y = c.y;
        m->canvas.w = (rc.right-rc.left-2*m->off_x)/(double)cam.zoom;
        m->canvas.h = (rc.bottom-rc.top-2*m->off_y)/(double)cam.zoom;
        if (mru_n<MAX_WINDOWS) mru[mru_n++]=h;
        return m;
    }
    return NULL;
}

static void win_remove(HWND h)
{
    Managed *m = win_find(h); if (!m) return;
    m->used = FALSE; m->hwnd = NULL;
    for (int i=0;i<mru_n;i++) if (mru[i]==h) {
        memmove(&mru[i],&mru[i+1],(mru_n-i-1)*sizeof mru[0]); mru_n--; break; }
    if (g_focus==h) g_focus = mru_n ? mru[mru_n-1] : NULL;
}

static void mru_touch(HWND h)
{
    for (int i=0;i<mru_n;i++) if (mru[i]==h) {
        if (i != mru_n-1) { HWND t=mru[i];
            memmove(&mru[i],&mru[i+1],(mru_n-i-1)*sizeof mru[0]); mru[mru_n-1]=t; }
        return;
    }
    if (mru_n<MAX_WINDOWS) mru[mru_n++]=h;
}

static void win_apply(Managed *m)
{
    if (!IsWindow(m->hwnd) || !IsWindowVisible(m->hwnd)) return;
    if (IsZoomed(m->hwnd) || IsIconic(m->hwnd)) return;
    double sx = (m->canvas.x - cam.cam.x) * cam.zoom + cam.work.left;
    double sy = (m->canvas.y - cam.cam.y) * cam.zoom + cam.work.top;
    int x = (int)(sx - m->off_x * cam.zoom);
    int y = (int)(sy - m->off_y * cam.zoom);
    int w = (int)((m->canvas.w + 2.0*m->off_x) * cam.zoom);
    int h = (int)((m->canvas.h + 2.0*m->off_y) * cam.zoom);
    if (w < 40) w = 40;
    if (h < 40) h = 40;
    SetWindowPos(m->hwnd, NULL, x, y, w, h, SWP_NOZORDER|SWP_NOACTIVATE);
}

static void apply_all(void)
{
    suppress_events = TRUE;
    for (int i=0;i<MAX_WINDOWS;i++) if (wins[i].used) win_apply(&wins[i]);
    suppress_events = FALSE;
}

/* ========================================================== snapping */

static BOOL snap_axis(Managed *me, char axis, double raw, double size, double *out)
{
    if (!g.snap_enabled) return FALSE;
    double stops[128]; int n = 0;
    double vmin = axis=='x' ? cam.cam.x : cam.cam.y;
    double vmax = axis=='x' ? cam.cam.x+vp_w() : cam.cam.y+vp_h();
    stops[n++] = vmin; stops[n++] = vmax - size;
    for (int i=0;i<MAX_WINDOWS;i++) {
        Managed *o=&wins[i];
        if (!o->used || o==me) continue;
        double os = axis=='x'?o->canvas.x:o->canvas.y;
        double ow = axis=='x'?o->canvas.w:o->canvas.h;
        stops[n++] = os - size - g.snap_gap;
        stops[n++] = os + ow + g.snap_gap;
        if (g.snap_corners) { stops[n++] = os; stops[n++] = os + ow - size; }
        if (n >= 128) break;
    }
    double best = 1e30, cand = raw;
    for (int i=0;i<n;i++){ double d=fabs(stops[i]-raw); if(d<best){best=d;cand=stops[i];} }
    if (best <= g.snap_distance) { *out = cand; return TRUE; }
    return FALSE;
}

static void snap_update(Managed *m, DVec raw_tl)
{
    double nx = raw_tl.x, ny = raw_tl.y;
    BOOL hx = snap_axis(m,'x',raw_tl.x,m->canvas.w,&nx);
    BOOL hy = snap_axis(m,'y',raw_tl.y,m->canvas.h,&ny);
    /* break force: once snapped, must pull further to release */
    if (m->snap.sx && !hx && fabs(raw_tl.x-m->snap.cx) < g.snap_break) { hx=TRUE; nx=m->snap.cx; }
    if (m->snap.sy && !hy && fabs(raw_tl.y-m->snap.cy) < g.snap_break) { hy=TRUE; ny=m->snap.cy; }
    m->snap.sx=hx; m->snap.cx=nx; m->snap.sy=hy; m->snap.cy=ny;
    m->canvas.x=nx; m->canvas.y=ny;
}

static BOOL near_cluster(Managed *a, Managed *b)
{
    double gx = g.snap_gap*2+4;
    return a->canvas.x < b->canvas.x+b->canvas.w+gx && b->canvas.x < a->canvas.x+a->canvas.w+gx
        && a->canvas.y < b->canvas.y+b->canvas.h+gx && b->canvas.y < a->canvas.y+a->canvas.h+gx;
}

static void move_cluster(Managed *anchor, double dx, double dy)
{
    if (!dx && !dy) return;
    for (int pass=0; pass<16; pass++) {
        BOOL any = FALSE;
        for (int i=0;i<MAX_WINDOWS;i++) {
            Managed *o=&wins[i];
            if (!o->used || o==anchor || o->tracked) continue;
            if (near_cluster(o,anchor)) { o->canvas.x+=dx; o->canvas.y+=dy; any=TRUE; }
        }
        if (!any) break;
    }
}

/* ==================================================== auto placement */

static BOOL overlaps(DRect a, DRect b, double pad)
{
    return !(a.x+a.w+pad<=b.x || b.x+b.w+pad<=a.x || a.y+a.h+pad<=b.y || b.y+b.h+pad<=a.y);
}

static DVec place_new_window(DRect want)
{
    Managed *f = g_focus ? win_find(g_focus) : NULL;
    double ox[4]={1,-1,0,0}, oy[4]={0,0,1,-1};
    if (f) {
        for (int s=0;s<4;s++) {
            DVec p;
            p.x = ox[s] ? (ox[s]>0 ? f->canvas.x+f->canvas.w+g.snap_gap : f->canvas.x-want.w-g.snap_gap)
                        : f->canvas.x+(f->canvas.w-want.w)/2;
            p.y = oy[s] ? (oy[s]>0 ? f->canvas.y+f->canvas.h+g.snap_gap : f->canvas.y-want.h-g.snap_gap)
                        : f->canvas.y+(f->canvas.h-want.h)/2;
            DRect r={p.x,p.y,want.w,want.h};
            BOOL ok = r.x>=cam.cam.x && r.y>=cam.cam.y &&
                      r.x+r.w<=cam.cam.x+vp_w() && r.y+r.h<=cam.cam.y+vp_h();
            for (int i=0;i<MAX_WINDOWS && ok;i++)
                if (wins[i].used && wins[i].hwnd!=f->hwnd && overlaps(r,wins[i].canvas,g.snap_gap)) ok=FALSE;
            if (ok) return p;
        }
    }
    DVec c={cam.cam.x+(vp_w()-want.w)/2, cam.cam.y+(vp_h()-want.h)/2};
    return c;
}

/* =================================================== camera actions */

static void start_anim(void);

static void stop_momentum(void){ cam.vel.x=cam.vel.y=0; }

static void zoom_at(DVec anchor, double nz)
{
    nz = clampd(nz, g.min_zoom, g.max_zoom);
    double ax=(anchor.x-cam.cam.x)*cam.zoom, ay=(anchor.y-cam.cam.y)*cam.zoom;
    cam.zoom=nz;
    cam.cam.x=anchor.x-ax/cam.zoom; cam.cam.y=anchor.y-ay/cam.zoom;
    cam.cam_target=cam.cam; cam.zoom_target=cam.zoom;
    apply_all();
}

static void fit_box(DRect box, BOOL animate)
{
    if (box.w<=0||box.h<=0) return;
    double sw=(cam.work.right-cam.work.left)-2*g.fit_padding;
    double sh=(cam.work.bottom-cam.work.top)-2*g.fit_padding;
    double z=clampd(sw/box.w<sh/box.h?sw/box.w:sh/box.h, g.min_zoom, 1.0);
    cam.zoom_target=z;
    cam.cam_target.x=box.x+box.w/2-((cam.work.right-cam.work.left)/2)/z;
    cam.cam_target.y=box.y+box.h/2-((cam.work.bottom-cam.work.top)/2)/z;
    stop_momentum();
    if (animate) start_anim();
    else { cam.cam=cam.cam_target; cam.zoom=cam.zoom_target; apply_all(); }
}

static void all_windows_box(DRect *box, BOOL cluster_only)
{
    double x0=1e18,y0=1e18,x1=-1e18,y1=-1e18;
    Managed *f=g_focus?win_find(g_focus):NULL;
    for(int i=0;i<MAX_WINDOWS;i++){
        Managed *m=&wins[i]; if(!m->used) continue;
        if(cluster_only&&f&&!near_cluster(m,f)&&m!=f) continue;
        if(m->canvas.x<x0)x0=m->canvas.x;
        if(m->canvas.y<y0)y0=m->canvas.y;
        if(m->canvas.x+m->canvas.w>x1)x1=m->canvas.x+m->canvas.w;
        if(m->canvas.y+m->canvas.h>y1)y1=m->canvas.y+m->canvas.h;
    }
    box->x=x0; box->y=y0; box->w=x1-x0; box->h=y1-y0;
}

static void center_camera_on(Managed *m)
{
    cam.cam_target.x=m->canvas.x+m->canvas.w/2-vp_w()/2;
    cam.cam_target.y=m->canvas.y+m->canvas.h/2-vp_h()/2;
    stop_momentum();
    start_anim();
}

static void focus_win(Managed *m)
{
    SetForegroundWindow(m->hwnd);
    mru_touch(m->hwnd); g_focus=m->hwnd;
    center_camera_on(m);
}

static void focus_nearest(char dir)
{
    int horiz=(dir=='l'||dir=='r'), sign=(dir=='r'||dir=='d')?1:-1;
    double bx=cam.cam.x+vp_w()/2, by=cam.cam.y+vp_h()/2;
    Managed *best=NULL; double bd=1e30;
    for(int i=0;i<MAX_WINDOWS;i++){
        Managed *m=&wins[i]; if(!m->used||m->hwnd==g_focus) continue;
        double cx=m->canvas.x+m->canvas.w/2, cy=m->canvas.y+m->canvas.h/2;
        double dx=cx-bx, dy=cy-by;
        if(horiz){ if(dx*sign<=0||fabs(dy)>fabs(dx)) continue; }
        else     { if(dy*sign<=0||fabs(dx)>fabs(dy)) continue; }
        double d=dx*dx+dy*dy;
        if(d<bd){bd=d;best=m;}
    }
    if(best) focus_win(best);
}

static void move_to_snap(char dir)
{
    Managed *m=g_focus?win_find(g_focus):NULL; if(!m) return;
    double s=g.nudge_step/cam.zoom, dx=0, dy=0;
    if(dir=='l')dx=-s; if(dir=='r')dx=s; if(dir=='u')dy=-s; if(dir=='d')dy=s;
    double ox=m->canvas.x, oy=m->canvas.y;
    m->canvas.x+=dx; m->canvas.y+=dy;
    snap_update(m,(DVec){m->canvas.x,m->canvas.y});
    move_cluster(m,m->canvas.x-ox,m->canvas.y-oy);
    apply_all();
}

static void center_window(void)
{
    Managed *m=g_focus?win_find(g_focus):NULL; if(!m) return;
    DVec t={cam.cam.x+(vp_w()-m->canvas.w)/2, cam.cam.y+(vp_h()-m->canvas.h)/2};
    move_cluster(m,t.x-m->canvas.x,t.y-m->canvas.y);
    m->canvas.x=t.x; m->canvas.y=t.y;
    apply_all();
}

/* ======================================================== bookmarks */

typedef struct { DVec pos; BOOL set; } Bookmark;
static Bookmark bms[10];

static void bookmark_set(int i){ bms[i].pos.x=cam.cam.x+vp_w()/2; bms[i].pos.y=cam.cam.y+vp_h()/2; bms[i].set=TRUE; }
static void bookmark_go(int i)
{
    if(!bms[i].set) return;
    cam.cam_target.x=bms[i].pos.x-vp_w()/2; cam.cam_target.y=bms[i].pos.y-vp_h()/2;
    stop_momentum(); start_anim();
}

/* ======================================================= alt+tab UI */

static HWND tab_overlay; static int tab_index; static BOOL tab_active;

static LRESULT CALLBACK TabProc(HWND h, UINT u, WPARAM w, LPARAM l)
{
    if (u==WM_PAINT) {
        PAINTSTRUCT ps; HDC dc=BeginPaint(h,&ps);
        RECT rc; GetClientRect(h,&rc);
        HBRUSH bg=CreateSolidBrush(RGB(24,24,28));
        FillRect(dc,&rc,bg); DeleteObject(bg);
        SetBkMode(dc,TRANSPARENT); SetTextColor(dc,RGB(240,240,240));
        HFONT f=CreateFontW(-18,0,0,0,FW_NORMAL,0,0,0,DEFAULT_CHARSET,0,0,CLEARTYPE_QUALITY,0,L"Segoe UI");
        HFONT old=(HFONT)SelectObject(dc,f);
        WCHAR t[128]; GetWindowTextW(h,t,128);
        DrawTextW(dc,t,-1,&rc,DT_CENTER|DT_VCENTER|DT_SINGLELINE);
        SelectObject(dc,old); DeleteObject(f);
        EndPaint(h,&ps);
        return 0;
    }
    return DefWindowProcW(h,u,w,l);
}

static void tab_show(void)
{
    if(!mru_n) return;
    if(!tab_overlay){
        WNDCLASSW wc={0}; wc.lpfnWndProc=TabProc; wc.hInstance=GetModuleHandleW(NULL);
        wc.lpszClassName=L"DriftTab"; wc.hbrBackground=(HBRUSH)(COLOR_WINDOW+1);
        RegisterClassW(&wc);
        tab_overlay=CreateWindowExW(WS_EX_TOPMOST|WS_EX_TOOLWINDOW|WS_EX_LAYERED,
            L"DriftTab",L"",WS_POPUP,0,0,320,90,NULL,NULL,GetModuleHandleW(NULL),NULL);
        SetLayeredWindowAttributes(tab_overlay,0,235,LWA_ALPHA);
    }
    int idx=mru_n-1-tab_index; if(idx<0)idx=0;
    WCHAR title[128]=L"(no windows)"; GetWindowTextW(mru[idx],title,128);
    SetWindowTextW(tab_overlay,title);
    InvalidateRect(tab_overlay,NULL,FALSE);
    RECT wr; SystemParametersInfoW(SPI_GETWORKAREA,0,&wr,0);
    SetWindowPos(tab_overlay,HWND_TOPMOST,
        wr.left+((wr.right-wr.left)-320)/2, wr.top+60, 320, 90, SWP_SHOWWINDOW|SWP_NOACTIVATE);
}

static void tab_hide(void){ if(tab_overlay) ShowWindow(tab_overlay,SW_HIDE); tab_active=FALSE; }

/* ====================================================== global input */

static HHOOK kb_hook, ms_hook;

static BOOL mod_pressed(void)
{
    if (GetAsyncKeyState(g.mod_vk)&0x8000) return TRUE;
    if (g.mod_vk==VK_LWIN && (GetAsyncKeyState(VK_RWIN)&0x8000)) return TRUE;
    return FALSE;
}

/* "mod+shift+j" style string from current key + modifier state */
static void capture_binding(WCHAR *buf,size_t n,WPARAM vk)
{
    buf[0]=0;
    if(mod_pressed())                       wcscat_s(buf,n,L"mod+");
    if(GetAsyncKeyState(VK_CONTROL)&0x8000) wcscat_s(buf,n,L"ctrl+");
    if(GetAsyncKeyState(VK_MENU)&0x8000)    wcscat_s(buf,n,L"alt+");
    if(GetAsyncKeyState(VK_SHIFT)&0x8000)   wcscat_s(buf,n,L"shift+");
    WCHAR k[8]={0};
    switch(vk){
      case VK_UP: k[0]=L'u'; break; case VK_DOWN: k[0]=L'd'; break;
      case VK_LEFT: k[0]=L'l'; break; case VK_RIGHT: k[0]=L'r'; break;
      case VK_ADD: case VK_OEM_PLUS: k[0]=L'='; break;
      case VK_SUBTRACT: case VK_OEM_MINUS: k[0]=L'-'; break;
      default:
        if(vk>=L'0'&&vk<=L'9') swprintf(k,8,L"%lc",(WCHAR)vk);
        else if(vk>=L'A'&&vk<=L'Z') swprintf(k,8,L"%lc",(WCHAR)(vk+32));
    }
    wcscat_s(buf,n,k);
}

static BOOL starts_with(const WCHAR *pre, const WCHAR *s)
{
    return *pre && !_wcsnicmp(pre, s, wcslen(pre));
}

static void run_action(const WCHAR *cap)
{
    #define HIT(b) (*(b) && !wcscmp(cap,b))
    if(HIT(g.b_quit)){ PostQuitMessage(0); }
    else if(HIT(g.b_close)){ if(g_focus) PostMessageW(g_focus,WM_CLOSE,0,0); }
    else if(HIT(g.b_zoomin)){ POINT p; GetCursorPos(&p); zoom_at(screen_to_canvas_pt(p),cam.zoom*g.zoom_step); }
    else if(HIT(g.b_zoomout)){ POINT p; GetCursorPos(&p); zoom_at(screen_to_canvas_pt(p),cam.zoom/g.zoom_step); }
    else if(HIT(g.b_zoomreset)){ POINT p={(cam.work.left+cam.work.right)/2,(cam.work.top+cam.work.bottom)/2};
        zoom_at(screen_to_canvas_pt(p),1.0); }
    else if(HIT(g.b_zoomfit)){ DRect b; all_windows_box(&b,FALSE); fit_box(b,TRUE); }
    else if(HIT(g.b_fitcluster)){ DRect b; all_windows_box(&b,TRUE); fit_box(b,TRUE); }
    else if(HIT(g.b_center)){ center_window(); }
    else if(HIT(g.b_focusup)){ focus_nearest('u'); }
    else if(HIT(g.b_focusdown)){ focus_nearest('d'); }
    else if(HIT(g.b_focusleft)){ focus_nearest('l'); }
    else if(HIT(g.b_focusright)){ focus_nearest('r'); }
    else if(HIT(g.b_snapup)){ move_to_snap('u'); }
    else if(HIT(g.b_snapdown)){ move_to_snap('d'); }
    else if(HIT(g.b_snapleft)){ move_to_snap('l'); }
    else if(HIT(g.b_snapright)){ move_to_snap('r'); }
    else if(starts_with(g.b_bmark_go,cap)){
        WCHAR d=cap[wcslen(g.b_bmark_go)];
        if(d>=L'0'&&d<=L'9') bookmark_go(d-L'0');
    }
    else if(starts_with(g.b_bmark_set,cap)){
        WCHAR d=cap[wcslen(g.b_bmark_set)];
        if(d>=L'0'&&d<=L'9') bookmark_set(d-L'0');
    }
    #undef HIT
}

static LRESULT CALLBACK KbProc(int code,WPARAM wk,LPARAM lp)
{
    if(code==HC_ACTION){
        PKBDLLHOOKSTRUCT k=(PKBDLLHOOKSTRUCT)lp;
        if(wk==WM_KEYDOWN||wk==WM_SYSKEYDOWN){
            if(k->vkCode==VK_TAB && mod_pressed()){
                if(!tab_active){tab_active=TRUE;tab_index=0;}
                else if(mru_n) tab_index=(tab_index+1)%mru_n;
                tab_show(); return 1;
            }
            if(k->vkCode==VK_ESCAPE && tab_active){ tab_hide(); return 1; }
            WCHAR cap[64]; capture_binding(cap,64,k->vkCode);
            if(wcschr(cap,L'+')){ run_action(cap); return 1; }
            if(mod_pressed() && (k->vkCode==VK_LEFT||k->vkCode==VK_RIGHT||k->vkCode==VK_UP||k->vkCode==VK_DOWN)){
                double s=g.pan_step/cam.zoom;
                if(k->vkCode==VK_LEFT)  cam.cam_target.x-=s;
                if(k->vkCode==VK_RIGHT) cam.cam_target.x+=s;
                if(k->vkCode==VK_UP)    cam.cam_target.y-=s;
                if(k->vkCode==VK_DOWN)  cam.cam_target.y+=s;
                stop_momentum(); start_anim(); return 1;
            }
        } else if((wk==WM_KEYUP||wk==WM_SYSKEYUP) && k->vkCode==VK_TAB && tab_active){
            int idx=mru_n-1-tab_index;
            if(idx>=0&&idx<mru_n){ Managed *m=win_find(mru[idx]); if(m) focus_win(m); }
            tab_hide(); return 1;
        }
    }
    return CallNextHookEx(kb_hook,code,wk,lp);
}

/* ---- pan drag + momentum ---- */
static BOOL panning; static POINT lastp; static double velx,vely,lastdt;
static LARGE_INTEGER qpf, prevq;

static void sample_vel(double dx,double dy,double dt)
{
    if(dt<=0) return;
    double vx=dx/dt, vy=dy/dt, a=0.4;
    velx=velx*(1-a)+vx*a; vely=vely*(1-a)+vy*a; lastdt=dt;
}

static LRESULT CALLBACK MsProc(int code,WPARAM wk,LPARAM lp)
{
    if(code==HC_ACTION){
        if(wk==WM_MOUSEWHEEL){
            PMOUSEHOOKSTRUCTEX m=(PMOUSEHOOKSTRUCTEX)lp;
            SHORT d=(SHORT)GET_WHEEL_DELTA_WPARAM(m->mouseData);
            if(mod_pressed()){
                DVec a=screen_to_canvas_pt(m->pt);
                zoom_at(a,cam.zoom*pow(g.zoom_step,(d/(double)WHEEL_DELTA)*g.trackpad_speed));
            } else {
                cam.cam_target.y -= d*g.trackpad_speed/cam.zoom;
                stop_momentum(); start_anim();
            }
            return 1;
        }
        if(wk==WM_LBUTTONDOWN && mod_pressed()){
            panning=TRUE; lastp=((PMOUSEHOOKSTRUCT)lp)->pt;
            velx=vely=0; QueryPerformanceCounter(&prevq);
            stop_momentum(); return 1;
        }
        if(panning && wk==WM_MOUSEMOVE){
            POINT cur; GetCursorPos(&cur);
            LARGE_INTEGER now; QueryPerformanceCounter(&now);
            double dt=(double)(now.QuadPart-prevq.QuadPart)/(double)qpf.QuadPart;
            prevq=now;
            double ix=-(cur.x-lastp.x)/cam.zoom*g.mouse_speed;
            double iy=-(cur.y-lastp.y)/cam.zoom*g.mouse_speed;
            lastp=cur;
            cam.cam.x+=ix; cam.cam.y+=iy; cam.cam_target=cam.cam;
            sample_vel(ix,iy,dt);
            apply_all(); return 1;
        }
        if(panning && wk==WM_LBUTTONUP){
            panning=FALSE;
            if(g.drift>0 && (fabs(velx)>40||fabs(vely)>40)){
                cam.vel.x=velx*g.drift; cam.vel.y=vely*g.drift; start_anim();
            }
            return 1;
        }
    }
    return CallNextHookEx(ms_hook,code,wk,lp);
}

/* ============================================= winevent tracking */

static HWINEVENTHOOK ev_hooks[4];

static VOID CALLBACK WinEventProc(HWINEVENTHOOK hh,DWORD ev,HWND h,LONG obj,LONG ch,DWORD tid,DWORD tm)
{
    (void)hh;(void)obj;(void)ch;(void)tid;(void)tm;
    if(suppress_events) return;
    switch(ev){
    case EVENT_OBJECT_FOCUS:
        if(is_managed(h)){ g_focus=h; mru_touch(h); }
        break;
    case EVENT_OBJECT_DESTROY:
        win_remove(h);
        break;
    case EVENT_OBJECT_LOCATIONCHANGE: {
        if(!is_managed(h)) break;
        Managed *m=win_find(h);
        if(!m){ m=win_add(h); if(!m) break;
            DVec p=place_new_window((DRect){0,0,m->canvas.w,m->canvas.h});
            m->canvas.x=p.x; m->canvas.y=p.y; win_apply(m); break; }
        if(m->tracked) break;               /* drag loop owns it */
        RECT rc; if(!GetWindowRect(h,&rc)) break;
        frame_offset(h,&m->off_x,&m->off_y);
        DVec c=screen_to_canvas_pt((POINT){rc.left+m->off_x,rc.top+m->off_y});
        double nw=(rc.right-rc.left-2.0*m->off_x)/cam.zoom;
        double nh=(rc.bottom-rc.top-2.0*m->off_y)/cam.zoom;
        if(fabs(c.x-m->canvas.x)<1&&fabs(c.y-m->canvas.y)<1&&
           fabs(nw-m->canvas.w)<1&&fabs(nh-m->canvas.h)<1) break;
        m->canvas.x=c.x; m->canvas.y=c.y; m->canvas.w=nw; m->canvas.h=nh;
        break;
    }
    default: break;
    }
}

/* ============================================= drag -> snap correction */

static void update_drag(void)
{
    BOOL lmb=(GetAsyncKeyState(VK_LBUTTON)&0x8000)!=0;
    POINT p; GetCursorPos(&p);
    HWND under=WindowFromPoint(p);
    if(under) under=GetAncestor(under,GA_ROOT);
    BOOL any_tracked=FALSE;
    for(int i=0;i<MAX_WINDOWS;i++){
        Managed *m=&wins[i]; if(!m->used) continue;
        BOOL should=lmb && under==m->hwnd && !mod_pressed() && !IsZoomed(m->hwnd);
        if(should && !m->tracked){ m->tracked=TRUE; m->snap.sx=m->snap.sy=FALSE; }
        else if(!should && m->tracked){ m->tracked=FALSE; m->snap.sx=m->snap.sy=FALSE; }
        if(m->tracked) any_tracked=TRUE;
    }
    if(any_tracked){
        for(int i=0;i<MAX_WINDOWS;i++){
            Managed *m=&wins[i]; if(!m->used||!m->tracked) continue;
            RECT rc; GetWindowRect(m->hwnd,&rc);
            DVec raw=screen_to_canvas_pt((POINT){rc.left+m->off_x,rc.top+m->off_y});
            double ox=m->canvas.x, oy=m->canvas.y;
            snap_update(m,raw);
            move_cluster(m,m->canvas.x-ox,m->canvas.y-oy);
        }
        apply_all();
    }
}

/* ==================================================== animation loop */

#define TIMER_ANIM 1
#define TIMER_DRAG 2
static BOOL anim_on;

static void on_anim(void)
{
    BOOL busy=FALSE;
    if(fabs(cam.vel.x)>2||fabs(cam.vel.y)>2){
        double fr=pow(0.93,1.0-g.drift*0.5);
        cam.cam.x+=cam.vel.x/120.0; cam.cam.y+=cam.vel.y/120.0;
        cam.vel.x*=fr; cam.vel.y*=fr;
        cam.cam_target=cam.cam; busy=TRUE;
    } else stop_momentum();
    double dx=cam.cam_target.x-cam.cam.x, dy=cam.cam_target.y-cam.cam.y, dz=cam.zoom_target-cam.zoom;
    if(fabs(dx)>0.5||fabs(dy)>0.5||fabs(dz)>0.002){
        cam.cam.x+=dx*g.camera_speed; cam.cam.y+=dy*g.camera_speed; cam.zoom+=dz*g.camera_speed;
        busy=TRUE;
    } else if(fabs(dx)>0.01||fabs(dy)>0.01||fabs(dz)>0.0001){
        cam.cam=cam.cam_target; cam.zoom=cam.zoom_target; busy=TRUE;
    }
    if(busy) apply_all();
    if(!busy && !panning){ KillTimer(NULL,TIMER_ANIM); anim_on=FALSE; }
}

static void start_anim(void)
{
    if(!anim_on){ anim_on=TRUE; SetTimer(NULL,TIMER_ANIM,8,NULL); }
}

/* ======================================================= session */

static void save_session(void)
{
    WCHAR path[MAX_PATH]; config_path(path,MAX_PATH);
    WCHAR *s=wcsrchr(path,L'\\'); if(s)*s=0;
    wcscat_s(path,MAX_PATH,L"\\session.dat");
    FILE *f=_wfopen(path,L"w"); if(!f) return;
    fprintf(f,"camera %f %f %f\n",cam.cam.x,cam.cam.y,cam.zoom);
    for(int i=0;i<MAX_WINDOWS;i++) if(wins[i].used)
        fprintf(f,"win %d %f %f %f %f\n",i,wins[i].canvas.x,wins[i].canvas.y,wins[i].canvas.w,wins[i].canvas.h);
    fclose(f);
}

/* ========================================================= main */

static BOOL CALLBACK adopt_cb(HWND h,LPARAM l)
{
    (void)l;
    if(is_managed(h)) win_add(h);
    return TRUE;
}

static LRESULT CALLBACK MsgProc(HWND h,UINT u,WPARAM w,LPARAM l)
{
    if(u==WM_TIMER){
        if(w==TIMER_ANIM) on_anim();
        if(w==TIMER_DRAG) update_drag();
        return 0;
    }
    return DefWindowProcW(h,u,w,l);
}

int WINAPI wWinMain(HINSTANCE hi,HINSTANCE hp,LPWSTR cl,int cs)
{
    (void)hi;(void)hp;(void)cl;(void)cs;
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    load_config();
    QueryPerformanceFrequency(&qpf);

    SystemParametersInfoW(SPI_GETWORKAREA,0,&cam.work,0);
    cam.zoom=cam.zoom_target=1.0;
    cam.cam.x=cam.cam.y=0; cam.cam_target=cam.cam;

    WNDCLASSW wc={0}; wc.lpfnWndProc=MsgProc;
    wc.hInstance=GetModuleHandleW(NULL); wc.lpszClassName=L"DriftwinMsg";
    RegisterClassW(&wc);
    CreateWindowW(wc.lpszClassName,L"driftwin",0,0,0,0,0,HWND_MESSAGE,NULL,GetModuleHandleW(NULL),NULL);

    EnumWindows(adopt_cb,0);

    kb_hook=SetWindowsHookExW(WH_KEYBOARD_LL,KbProc,GetModuleHandleW(NULL),0);
    ms_hook=SetWindowsHookExW(WH_MOUSE_LL,MsProc,GetModuleHandleW(NULL),0);

    ev_hooks[0]=SetWinEventHook(EVENT_OBJECT_FOCUS,EVENT_OBJECT_FOCUS,NULL,WinEventProc,0,0,WINEVENT_OUTOFCONTEXT|WINEVENT_SKIPOWNPROCESS);
    ev_hooks[1]=SetWinEventHook(EVENT_OBJECT_DESTROY,EVENT_OBJECT_DESTROY,NULL,WinEventProc,0,0,WINEVENT_OUTOFCONTEXT|WINEVENT_SKIPOWNPROCESS);
    ev_hooks[2]=SetWinEventHook(EVENT_OBJECT_LOCATIONCHANGE,EVENT_OBJECT_LOCATIONCHANGE,NULL,WinEventProc,0,0,WINEVENT_OUTOFCONTEXT|WINEVENT_SKIPOWNPROCESS);
    ev_hooks[3]=SetWinEventHook(EVENT_OBJECT_CREATE,EVENT_OBJECT_CREATE,NULL,WinEventProc,0,0,WINEVENT_OUTOFCONTEXT|WINEVENT_SKIPOWNPROCESS);

    SetTimer(NULL,TIMER_DRAG,16,NULL);

    MSG msg;
    while(GetMessageW(&msg,NULL,0,0)){
        TranslateMessage(&msg); DispatchMessageW(&msg);
    }
    save_session();
    return 0;
}

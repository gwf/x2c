import "x2cui" with App, Ui;
#include <math.h>

typedef struct Params {
  float speed;
  float gravity;
  float spin;
  int stars;
  float radius;
  float trail;
  bool glow;
  cui_color tint;
} Params;

typedef struct Scene { Params p; int mode; float time; } Scene;

static float frac(float x) => x - floorf(x);

static cui_vec2 point(Scene s, int i, float t) {
  float a = frac(i * 0.618034f);
  float b = frac(i * 0.329781f);
  float c = frac(i * 0.782315f);
  float phase = t + b * 6.2832f;
  float g = s.p.gravity;
  float w = s.p.spin;
  if (s.mode == 1) {
    float u = frac(t * 0.32f + b);
    float x = (a - 0.5f) * u * 1.9f + w * sinf(phase * 3) * u * 0.18f;
    return (cui_vec2){x, 0.42f - (2.1f + c) * u + 2.9f * g * u * u};
  }
  if (s.mode == 2) {
    float x = frac(a + t * 0.05f) - 0.5f;
    float y = g * 0.19f * sinf(10*x + t + w*b) + 0.09f * cosf(x*17 - t + c) + 0.16f * (b-0.5f);
    return (cui_vec2){x, y};
  }
  float r = 0.024f + 0.45f*a;
  float theta = w * a * 4 + (i % 3) * 2.0944f + t * 0.6f + g * sinf(t - r*5) * 0.45f + (c - 0.5f) * (0.4f + b);
  return (cui_vec2){r*cosf(theta), r*sinf(theta)};
}

static void paint(cui_ctx *ctx, cui_rect area, void *data) {
  Ui ui = ctx;
  Scene s = *(Scene *)data;
  Params p = s.p;
  float cx = area.x + area.w/2, cy = area.y + area.h/2;
  float h = area.h, w = area.w;
  if (s.mode == 0) { h = fminf(w,h); w=fminf(w,1.42f*h); }
  ui.draw_rect(area, (cui_corners){0}, (cui_color){7,10,28,255});
  for (int i=0; i<130; ++i) {
    cui_vec2 star = {area.x+frac(i*0.75488f)*area.w,area.y+frac(i*0.56984f)*area.h};
    ui.draw_circle(star, 0.8f, (cui_color){135,165,230,100});
  }
  for (int i=1; i<=p.stars; ++i) {
    cui_vec2 pos = point(s,i,s.time);
    cui_vec2 q = {cx + w*pos.x, cy + h*pos.y};
    if (fabsf(pos.y)>0.49f || fabsf(q.x-cx)>area.w/2-3) continue;
    cui_color ink = p.tint;
    if (i%4==0) ink = (cui_color){157,126,255,255};
    if (i%7==0) ink = (cui_color){255,234,194,255};
    float size = p.radius*fminf(1,0.45f+h/680)*(0.26f+frac(i*0.38234f));
    if (p.glow) {
      ink.a = 16;
      ui.draw_circle(q, 5*size, ink);
      ink.a = 42;
      ui.draw_circle(q, 2.4f*size, ink);
    }
    if (p.trail>0) {
      cui_vec2 old = point(s,i,s.time-p.trail);
      cui_vec2 v = {cx+w*old.x,cy+h*old.y};
      ink.a = 115;
      if (fabsf(old.x-pos.x)<0.25f && fabsf(old.y-pos.y)<0.26f && fabsf(old.y)<0.49f && fabsf(v.x-cx)<area.w/2)
        ui.draw_line(v,q,size,ink);
    }
    ink.a = 240;
    ui.draw_circle(q,size,ink);
  }
}

int main(void) {
  App app = auto App.open(title: "Particle Studio", width: 538, height: 840);
  Scene presets[3] = {
    {{1,1,1.45f,550,2.1f,0.14f,true,{63,224,245,255}},0,0},
    {{1.3f,1,0.6f,400,2.6f,0.08f,true,{255,132,58,255}},1,0},
    {{1,1,1.2f,700,1.8f,0.06f,true,{84,251,183,255}},2,0}
  };
  Scene s = presets[0], saved = s;
  Scene history[64];
  int count=0;
  bool paused=false, stored=false, dragging=false;
  bool focus=false;
  float cooldown=0;
  while (app.frame()) {
    Ui ui = app.ui();
    Scene before = s;
    bool record=false, editing=false;
    cui_vec2 viewport=ui.viewport_size();
    bool compact=viewport.y<760;
    ui.column (pad: compact ? 8 : 12, gap: compact ? 6 : 10, width: fill, height: fill) {
      ui.row (width: fill, gap: 6, align: center) {
        ui.heading("Particle Studio", 2);
        ui.spacer();
        if (ui.button(paused ? "Resume" : "Pause", variant: primary, size: sm)) paused=!paused;
        if (ui.button("Reset", size: sm)) { s=presets[s.mode]; record=true; }
        if (ui.button("Undo", disabled: count==0, size: sm)) {
          float now=s.time;
          s=history[--count];
          s.time=now;
        }
      }
      ui.row (width: fill, gap: 6, align: center) {
        if (ui.button("Galaxy", size: sm)) { s=presets[0]; record=true; }
        if (ui.button("Embers", size: sm)) { s=presets[1]; record=true; }
        if (ui.button("Tide", size: sm)) { s=presets[2]; record=true; }
        ui.spacer();
        String name = s.mode==0 ? "Galaxy" : s.mode==1 ? "Embers" : "Tide";
        String state = paused ? "Paused" : "Live";
        ui.text(%"$name   /   $state   /   $(s.p.stars) particles",size: 13);
      }
      ui.canvas("preview",fill,fill,paint,&s,sizeof s);
      if (!focus) {
        Params p=s.p;
        ui.row (width: fill, gap: 16, align: start) {
          ui.column (width: fill, gap: 4) {
            ui.heading("Motion",3);
            editing=ui.parameters("settings",p,
              speed: {label: "Speed",min: 0.1f,max: 4,step: 0.1f},
              gravity: {label: "Force",min: 0.2f,max: 1.6f,step: 0.02f},
              spin: {label: "Twist",min: -3,max: 3,step: 0.05f},
              stars: {label: "Particles",min: 50,max: 1000,step: 10}, radius: {visible: false}, trail: {visible: false}, glow: {visible: false}, tint: {visible: false});
          }
          ui.column (width: fill, gap: 4) {
            ui.heading("Light",3);
            if (ui.parameters("light",p, speed: {visible: false}, gravity: {visible: false}, spin: {visible: false}, stars: {visible: false},
              radius: {label: "Size",min: 0.5f,max: 5,step: 0.1f},
              trail: {label: "Trail",min: 0,max: 0.3f,step: 0.01f},
              glow: {label: "Glow"},tint: {label: "Color"})) editing=true;
          }
        }
        s.p=p;
      }
      ui.row (width: fill, gap: 6, align: center) {
        if (ui.button(focus ? "Show controls" : "Hide controls", size: sm)) focus=!focus;
        if (!focus && viewport.x>480) ui.text("Drag labels to edit", size: 12, color: text_muted);
        ui.spacer();
        if (stored && viewport.x>420) ui.text(%"Saved  /  $(saved.p.stars)", size: 13);
        if (ui.button("Save", size: sm)) { saved=s; stored=true; }
        if (ui.button("Recall",disabled: !stored, size: sm)) { s=saved; record=true; }
      }
    }
    if (record || (editing && !dragging)) {
      if (count==64) {
        for (int j=1;j<64;j++) history[j-1]=history[j];
        count--;
      }
      history[count++]=before;
    }
    if (editing) cooldown=0.28f;
    else cooldown-=ui.delta_time();
    dragging=!record && cooldown>0;
    if (!paused) {
      s.time+=s.p.speed*ui.delta_time();
      ui.request_redraw();
    }
  }
  return 0;
}

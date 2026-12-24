/* Included only by the local loader test driver. All other application exports
 * in this artificial library are inert; this exercises the Pascal ABI, not Rune. */
typedef unsigned int u32;
typedef unsigned long long u64;
typedef void (*wake_fn)(void*,u64,u32);
typedef struct {u32 size, kind; void *display, *window; u32 w, h; float scale; u32 reserved;} surface;
typedef struct {u32 size, kind, mods, code; float x, y, dx, dy; const unsigned char *text; u32 len, reserved;} input;
typedef char qa_surface_width[sizeof(surface)==40?1:-1];
typedef char qa_input_width[sizeof(input)==48?1:-1];
#ifdef _WIN32
int _fltused=0; /* The MSVC test DLL uses /noentry /nodefaultlib. */
#endif
static const u64 id=0x1122334455667788ULL;
static int live,bound,busy_close,hidden;
static u32 generation;
/* Only the Win scheduler test calls this fixture-only entry point. The default
 * session layout/input oracle below still requires its exact synthetic descriptor. */
static int scripted_frame, frame_status;
static u32 frame_flags, frame_next;
FN void qa_set_embed_frame_result(int status,u32 flags,u32 next){
    scripted_frame=1;frame_status=status;frame_flags=flags;frame_next=next;
}
static wake_fn wake;
static void *wake_ctx;
static int eq(const input *p,const unsigned char *s,u32 n) {
    u32 i;if(n!=p->len||(!p->text&&n))return 0;
    for(i=0;i<n;++i)if(p->text[i]!=s[i])return 0;
    return 1;
}
static int surface_ok(const surface *s){
    if(scripted_frame)return s&&s->size==sizeof(surface)&&s->kind==1&&s->window&&
        !s->display&&s->w&&s->h&&s->scale>=1.0f&&!s->reserved;
    return s&&s->size==sizeof(surface)&&s->window==(void*)7&&s->w==96&&s->h==50
        &&s->scale==1.5f&&!s->reserved&&((s->kind==1&&!s->display)||(s->kind==2&&s->display==(void*)9));
}
FN int rune_bridge_embed_open_v1(void *h,const surface *s,wake_fn w,void *ctx,u64 *session,u32 *gen){
    if(!s||!w||!session||!gen||h!=&calls)return -1;
    if(s->kind==3)return -11;
    if(!surface_ok(s))return -1;
    if(live)return -9;
    live=bound=1;busy_close=!scripted_frame;hidden=0;wake=w;wake_ctx=ctx;*session=id;*gen=++generation;
    w(ctx,id,*gen);return 0;
}
FN int rune_bridge_embed_bind_v1(u64 session,const surface *s,wake_fn w,void *ctx,u32 *gen){
    if(!live||session!=id||bound||!gen||!w||!surface_ok(s))return -1;
    bound=1;wake=w;wake_ctx=ctx;*gen=++generation;w(ctx,id,*gen);return 0;
}
FN int rune_bridge_embed_unbind_v1(u64 session){
    if(!live||session!=id||!bound)return -5;
    bound=0;wake=0;wake_ctx=0;return 0;
}
FN int rune_bridge_embed_close_v1(u64 session){
    if(!live||session!=id)return -5;
    if(busy_close){busy_close=0;return -9;}live=bound=0;wake=0;wake_ctx=0;return 0;
}
FN int rune_bridge_embed_resize_v1(u64 session,u32 w,u32 h,float s){
    if(scripted_frame)return session==id&&bound&&w&&h&&s>=1.0f?0:-6;
    return session==id&&bound&&w==211&&h==111&&s==1.25f?0:-6;
}
FN int rune_bridge_embed_frame_v1(u64 session,u32 *flags,u32 *next){
    if(!live||!bound||session!=id||!flags||!next)return -1;
    if(scripted_frame&&!hidden){*flags=frame_flags;*next=frame_next;return frame_status;}
    *flags=hidden?0:3;*next=hidden?0xffffffffu:17;return 0;
}
FN int rune_bridge_embed_input_v1(u64 session,const input *p,u32 *handled){
    int ok=0;
    static const unsigned char committed[]={65,240,159,153,130,90}, preedit[]={206,177};
    if(!live||!bound||session!=id||!p||p->size!=sizeof(*p)||p->reserved||!handled)return -1;
    *handled=1;
    switch(p->kind){
    case 1:case 2:case 3:case 6:
        ok=p->x==1.5f&&p->y==2.5f&&p->mods==3&&p->code==0&&p->len==0&&!p->text&&
          (p->kind==6?(p->dx==-7.25f&&p->dy==11.0f):(p->dx==0&&p->dy==0));
        if(ok&&p->kind==2&&qa_cb)qa_cb(qa_ctx,"Ribbon","press","{}");
        break;
    case 4:case 5:case 11:ok=p->mods==0&&p->code==0&&!p->text&&!p->len;break;
    case 7:case 8:ok=p->mods==17&&eq(p,(const unsigned char*)"Tab",3);*handled=0;break;
    case 9:ok=p->mods==0&&p->code==0&&eq(p,committed,6);break;
    case 10:ok=p->mods==0&&(p->code==0||p->code==3)&&eq(p,preedit,2);break;
    case 12:case 13:case 14:ok=p->code<=1&&p->mods==0&&!p->text&&!p->len;if(ok&&p->kind==13)hidden=!p->code;break;
    }
    return ok?0:-3;
}

/* Actual matched owner-data68 external C11 consumer. No GUI/input/source effect.
   Uses the unmodified shipped loader, exact generated headers, one disposable host. */
#include "rune_loader.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <inttypes.h>
#include <errno.h>
#ifdef _WIN32
#include <wchar.h>
#define ENTRY wmain
#define ARG wchar_t
#else
#define ENTRY main
#define ARG char
#endif

static unsigned checks, callbacks;
static void need(int ok, const char *why) {
    if (!ok) { fprintf(stderr, "owner-data68 C11 failed: %s\n", why); exit(1); }
    ++checks;
}
static void RUNE_BRIDGE_CALL callback(void *ctx, const char *id, const char *kind, const char *payload) {
    (void)ctx; (void)id; (void)kind; (void)payload; ++callbacks;
}
static uint64_t num(const char *json, const char *key) {
    const char *q = strstr(json,key); char *end; unsigned long long v;
    need(q!=NULL, "expected exact JSON number field");
    q=strchr(q,':'); need(q!=NULL, "number separator");
    errno=0; v=strtoull(q+1,&end,10);
    need(errno==0&&end!=q+1&&v!=0&&(*end==','||*end=='}'), "nonzero numeric identity");
    return (uint64_t)v;
}
static uint32_t nbytes(const char *s) { size_t n=strlen(s); need(n>0&&n<4096,"authored bounded request"); return (uint32_t)n; }
typedef int32_t (RUNE_BRIDGE_CALL *Exchange)(RuneHost *, const uint8_t *, uint32_t, uint8_t *, uint32_t, uint32_t *);
static void mutate(Exchange f, RuneHost *h, const char *req) {
    uint32_t sentinel=77;
    need(f(h,(const uint8_t*)req,nbytes(req),NULL,0,&sentinel)==RUNE_BRIDGE_BAD_ARGUMENT && sentinel==77,"status-only mutation rejects output count");
    need(f(h,(const uint8_t*)req,nbytes(req),NULL,0,NULL)==RUNE_BRIDGE_OK,"exact mutation");
}
static void read_span(Exchange f, RuneHost *h, const char *req, char *out, uint32_t cap) {
    uint32_t n=0, got=0; uint8_t small[8], guard[8]; memset(small,0xAA,sizeof(small)); memset(guard,0xAA,sizeof(guard));
    need(f(h,(const uint8_t*)req,nbytes(req),NULL,0,&n)==RUNE_BRIDGE_OK && n>8 && n<cap,"length read sizing");
    need(f(h,(const uint8_t*)req,nbytes(req),small,8,&got)==RUNE_BRIDGE_BUFFER_SHORT&&got==n&&!memcmp(small,guard,sizeof(small)),"short no output mutation");
    memset(out,0xAA,cap);
    need(f(h,(const uint8_t*)req,nbytes(req),(uint8_t*)out,cap,&got)==RUNE_BRIDGE_OK&&got==n&&(uint8_t)out[n]==0xAA,"exact non-NUL span boundary");
    out[n]='\0'; /* caller-owned convenience terminator, not part of wire */
}
int ENTRY(int argc, ARG **argv) {
    RuneLibrary api={0}; RuneHost *h; char message[256], req[4096], current[16384], prior[16384];
    unsigned char contract[32]; const unsigned char expected[32]=RUNE_BRIDGE_CONTRACT_BYTES;
    uint32_t n=0, got=0; uint64_t g=0,r=0,epoch=0,de=0; int written;
    const char layout[]="{\"kind\":\"form\",\"name\":\"Root\",\"w\":320,\"h\":240,\"children\":[{\"kind\":\"table\",\"name\":\"Grid\",\"x\":12,\"y\":12,\"w\":240,\"h\":204,\"data_nav\":{\"empty_view\":true}},{\"kind\":\"tree\",\"name\":\"Tree\",\"x\":4,\"y\":4,\"w\":280,\"h\":200,\"data_nav\":{\"title\":\"Outline\"}},{\"kind\":\"edit\",\"name\":\"Plain\",\"text\":\"seed\",\"max_length\":64,\"w\":150,\"h\":32},{\"kind\":\"edit\",\"name\":\"Derived\",\"text\":\"SEED\",\"max_length\":64,\"read_only\":true,\"w\":150,\"h\":32}]}";
    const char table[]="{\"op\":\"install\",\"snapshot\":{\"columns\":[{\"key\":\"one\",\"label\":\"Name\",\"width\":240.0,\"editable\":false}],\"rows\":[{\"key\":\"row.0\",\"cells\":[\"same label\"]},{\"key\":\"row.1\",\"cells\":[\"same label\"]},{\"key\":\"row.2\",\"cells\":[\"same label\"]},{\"key\":\"row.3\",\"cells\":[\"same label\"]},{\"key\":\"row.4\",\"cells\":[\"same label\"]},{\"key\":\"row.5\",\"cells\":[\"same label\"]},{\"key\":\"row.6\",\"cells\":[\"same label\"]},{\"key\":\"row.7\",\"cells\":[\"same label\"]},{\"key\":\"row.8\",\"cells\":[\"same label\"]},{\"key\":\"row.9\",\"cells\":[\"same label\"]},{\"key\":\"row.10\",\"cells\":[\"same label\"]},{\"key\":\"row.11\",\"cells\":[\"same label\"]},{\"key\":\"row.12\",\"cells\":[\"same label\"]},{\"key\":\"row.13\",\"cells\":[\"same label\"]},{\"key\":\"row.14\",\"cells\":[\"same label\"]},{\"key\":\"row.15\",\"cells\":[\"same label\"]}],\"selection\":\"clear\",\"sort\":null}}";
    const char outline[]="{\"op\":\"install\",\"snapshot\":{\"nodes\":[{\"key\":\"a\",\"parent\":null,\"label\":\"Same\",\"enabled\":true,\"has_children\":false,\"expanded\":false,\"children\":{\"state\":\"leaf\"}},{\"key\":\"b\",\"parent\":null,\"label\":\"Same\",\"enabled\":true,\"has_children\":false,\"expanded\":false,\"children\":{\"state\":\"leaf\"}}],\"selection\":\"clear\"}}";
    const char editor_get[]="{\"op\":\"get\",\"target\":\"Plain\"}";
    const char window_get[]="{\"op\":\"get\",\"name\":\"Grid\"}";
    need(argc==2,"absolute matched DLL path argument");
    need(rune_example_open(&api,argv[1],message,sizeof(message))!=0,"shipped matched loader");
    need(api.rune_bridge_sdk_contract_v1(contract,(uint32_t)sizeof(contract))==RUNE_BRIDGE_OK&&!memcmp(contract,expected,32),"exact ABI marker");
    h=api.rune_host_create(callback,NULL); need(h!=NULL,"disposable real host");
    need(api.rune_bridge_load_tree(h,layout)==RUNE_BRIDGE_OK,"actual neutral document");

    /* External tree: short mutating response must be known no-effect;
       full publication has NUL and passive readback. */
    need(api.rune_bridge_owner_tree_patch_v1(h,"Tree",outline,NULL,0,&n)==RUNE_BRIDGE_BUFFER_SHORT&&n>1&&n<sizeof(current),"tree install short known no effect");
    need(api.rune_bridge_owner_tree_get_v1(h,"Tree",NULL,0,&got)!=RUNE_BRIDGE_OK,"short did not install tree");
    memset(current,0xAA,(uint32_t)sizeof(current));
    need(api.rune_bridge_owner_tree_patch_v1(h,"Tree",outline,current,(uint32_t)sizeof(current),&n)==RUNE_BRIDGE_OK && n>1&&n<sizeof(current)&&!current[n-1]&&(uint8_t)current[n]==0xAA,"tree full publication exact NUL boundary");
    need(api.rune_bridge_owner_tree_get_v1(h,"Tree",NULL,0,&n)==RUNE_BRIDGE_OK&&n>1&&n<sizeof(current),"tree get sizing");
    memset(current,0xAA,(uint32_t)sizeof(current));
    need(api.rune_bridge_owner_tree_get_v1(h,"Tree",current,(uint32_t)sizeof(current),&got)==RUNE_BRIDGE_OK&&got==n&&!current[n-1]&&(uint8_t)current[n]==0xAA,"tree get exact NUL boundary");
    need(strstr(current,"\"interactive\":false")!=NULL&&strstr(current,"\"key\":\"a\"")!=NULL&&strstr(current,"\"key\":\"b\"")!=NULL,"passive stable duplicate outline");

    /* External editor: model only, status-only install and exact non-NUL get. */
    read_span(api.rune_bridge_owner_editor_v1,h,editor_get,current,(uint32_t)sizeof(current));
    epoch=num(current,"\"document_epoch\"");
    need(strstr(current,"\"group\":null")!=NULL&&strstr(current,"\"presented\":null")!=NULL,"initial editor model has no source gesture");
    written=snprintf(req,sizeof(req),"{\"op\":\"install_at\",\"target\":\"Plain\",\"expected_epoch\":%" PRIu64 ",\"group\":{\"generation\":0,\"revision\":1,\"dirty\":false,\"fields\":[{\"name\":\"Plain\",\"occurrence\":0,\"editable\":true,\"max_units\":64,\"draft\":\"seed\",\"raw\":\"seed\",\"committed\":\"seed\",\"display\":\"seed\",\"selection\":{\"anchor\":0,\"focus\":4},\"error\":null},{\"name\":\"Derived\",\"occurrence\":0,\"editable\":false,\"max_units\":64,\"draft\":\"SEED\",\"raw\":\"SEED\",\"committed\":\"SEED\",\"display\":\"SEED\",\"selection\":null,\"error\":null}]}}",epoch);
    need(written>0&&(size_t)written<sizeof(req),"exact editor request fits");
    mutate(api.rune_bridge_owner_editor_v1,h,req);
    read_span(api.rune_bridge_owner_editor_v1,h,editor_get,current,(uint32_t)sizeof(current));
    need(strstr(current,"\"display\":\"SEED\"")!=NULL&&strstr(current,"\"presented\":null")!=NULL,"editor authoritative model is not actual focus");
    memcpy(prior,current,strlen(current)+1);
    need(api.rune_bridge_owner_editor_v1(h,(const uint8_t*)req,nbytes(req),NULL,0,NULL)==RUNE_BRIDGE_BUSY,"duplicate editor install not replayed");
    read_span(api.rune_bridge_owner_editor_v1,h,editor_get,current,(uint32_t)sizeof(current));
    need(!strcmp(prior,current),"duplicate editor install inert");

#ifdef _WIN32
    /* The actual first read-only bounded window: existing table + cell
       staging -> new external window installation -> exact canonical Get. */
    need(api.rune_bridge_table_patch_v1(h,"Grid",table,&g,&r)==RUNE_BRIDGE_OK&&g&&r,"finite table install");
    written=snprintf(req,sizeof(req),"{\"op\":\"enable\",\"expected\":{\"generation\":%" PRIu64 ",\"revision\":%" PRIu64 "},\"source_epoch\":1,\"capabilities\":{\"press\":false,\"double\":false,\"enter\":false,\"copy\":false},\"active\":null}",g,r);
    need(written>0&&(size_t)written<sizeof(req),"exact cell enable request");
    need(api.rune_bridge_table_cell_patch_v1(h,"Grid",req,&g,&r)==RUNE_BRIDGE_OK&&g&&r,"read-only cell enable");
    need(api.rune_bridge_table_cell_get_v1(h,"Grid",current,(uint32_t)sizeof(current),&n)==RUNE_BRIDGE_OK&&n>1&&n<sizeof(current)&&!current[n-1],"current exact cell version");
    de=num(current,"\"data_epoch\"");
    written=snprintf(req,sizeof(req),"{\"op\":\"install_at\",\"name\":\"Grid\",\"expected\":{\"generation\":%" PRIu64 ",\"revision\":%" PRIu64 ",\"data_epoch\":%" PRIu64 "},\"order\":{\"stamp\":{\"source_epoch\":1,\"order_epoch\":1,\"content_revision\":1,\"extent_epoch\":1},\"total\":513,\"capacity\":16,\"profile\":{\"kind\":\"intrinsic_ordinal\",\"layout_epoch\":1,\"styles\":[{\"size\":13.0,\"bold\":false,\"italic\":false,\"wrap\":true,\"family\":\"rune_sans\"}]},\"columns\":[{\"key\":\"one\",\"label\":\"Name\",\"width\":240.0,\"editable\":false}],\"sort\":null},\"range\":{\"start\":0,\"count\":16},\"anchor\":{\"row\":\"row.500\",\"column\":\"one\",\"index\":500,\"order_epoch\":1}}",g,r,de);
    need(written>0&&(size_t)written<sizeof(req),"exact window install request");
    mutate(api.rune_bridge_owner_window_v1,h,req);
    read_span(api.rune_bridge_owner_window_v1,h,window_get,current,(uint32_t)sizeof(current));
    need(strstr(current,"\"total\":513")!=NULL&&strstr(current,"\"count\":16")!=NULL&&strstr(current,"\"index\":500")!=NULL&&strstr(current,"\"active\":null")!=NULL,"canonical bounded page/off-page anchor");
    memcpy(prior,current,strlen(current)+1);
    written=snprintf(req,sizeof(req),"{\"op\":\"claim\",\"name\":\"Grid\",\"receipt\":{\"serial\":1,\"mode\":\"intrinsic_ordinal\",\"source_epoch\":1,\"order_epoch\":1,\"content_revision\":1,\"extent_epoch\":1,\"generation\":%" PRIu64 ",\"revision\":%" PRIu64 ",\"data_epoch\":%" PRIu64 ",\"start\":1,\"count\":16,\"session\":1,\"attachment\":1,\"activation\":1,\"viewport_epoch\":1,\"input_epoch\":2,\"focus_epoch\":1,\"frame\":2}}",g,r,de);
    need(written>0&&(size_t)written<sizeof(req),"exact forged read test descriptor");
    need(api.rune_bridge_owner_window_v1(h,(const uint8_t*)req,nbytes(req),NULL,0,NULL)==RUNE_BRIDGE_STALE,"no user-generated headless receipt authority");
    read_span(api.rune_bridge_owner_window_v1,h,window_get,current,(uint32_t)sizeof(current));
    need(!strcmp(prior,current),"forged offer cannot alter current source page");
#else
    (void)table; (void)g; (void)r; (void)de;
    n=55;
    need(api.rune_bridge_owner_window_v1(h,(const uint8_t*)window_get,nbytes(window_get),NULL,0,&n)==RUNE_BRIDGE_UNSUPPORTED&&n==55,"explicit portable window unsupported without effects");
#endif
    need(callbacks==0,"headless model calls emitted no source actions");
    need(api.rune_host_destroy(h)==RUNE_BRIDGE_OK,"destroy host once");
    rune_example_close(&api);
    printf("PASS C11 owner-data68 checks=%u\n",checks);
    return 0;
}

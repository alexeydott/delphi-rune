/* Independent external C11 headless SearchBox exact semantic smoke.
 * Public shipped loader/header only; no native/source claim, synthetic callback,
 * UI, renderer, private host/data or replay of unrelated suites. */
#include "rune_loader.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#ifdef _WIN32
#include <wchar.h>
#endif

_Static_assert(sizeof(void*)==8,"x64 C consumer");
_Static_assert(sizeof(RuneRibbonSourceClaimV1)==96 && _Alignof(RuneRibbonSourceClaimV1)==8,"unchanged source claim ABI");
static unsigned checks,calls;
static void need(int pass,const char *why) {
    ++checks;if(!pass){(void)fprintf(stderr,"FAIL SearchBox C11 %s\n",why);exit(1);}
}
static void RUNE_BRIDGE_CALL event(void *user,const char *name,const char *kind,const char *body) {
    (void)user;(void)name;(void)kind;(void)body;++calls;
}
static void readback(const RuneLibrary *api,RuneHost *host,char *out,uint32_t cap) {
    uint32_t n=0,got=0;
    unsigned char b[32],before[32];
    memset(b,0xD7,sizeof(b));memset(before,0xD7,sizeof(before));
    need(api->rune_bridge_ribbon_get_v1(host,"Ribbon",NULL,0,&n)==RUNE_BRIDGE_OK && n>2 && n<cap,"actual bounded output size");
    need(api->rune_bridge_ribbon_get_v1(host,"Ribbon",(char*)b+3,5,&got)==RUNE_BRIDGE_BUFFER_SHORT && got==n && memcmp(b,before,sizeof(b))==0,"short output exact no mutation");
    memset(out,0xB7,cap);
    need(api->rune_bridge_ribbon_get_v1(host,"Ribbon",out,cap,&got)==RUNE_BRIDGE_OK && got==n && out[n-1]=='\0' && (unsigned char)out[n]==0xB7u,"actual canonical model exact byte boundary");
}
static void invalid(const RuneLibrary *api,RuneHost *host,const char *bad,const char *before,char *after,uint32_t cap) {
    need(api->rune_bridge_ribbon_patch_v1(host,"Ribbon",bad)!=RUNE_BRIDGE_OK,"invalid typed patch denied");
    readback(api,host,after,cap);
    need(strcmp(before,after)==0,"invalid patch atomic canonical readback");
}
#ifdef _WIN32
int wmain(int argc,wchar_t **argv)
#else
int main(int argc,char **argv)
#endif
{
    RuneLibrary api={0};RuneHost *host;
    unsigned char marker[32];static const unsigned char expected[]=RUNE_BRIDGE_CONTRACT_BYTES;
    char msg[192],before[65536],after[65536];
    const char tree[]="{\"name\":\"Root\",\"kind\":\"form\",\"w\":500,\"h\":180,\"children\":[{\"name\":\"Ribbon\",\"kind\":\"ribbon\",\"x\":0,\"y\":0,\"w\":500,\"h\":130}]}";
    const char xml[]="<customUI><ribbon><tabs><tab id=\"home\" label=\"Home\"><group id=\"g\" label=\"Search\">"
        "<searchBox id=\"q\" label=\"Search\" onDraft=\"Draft\" onSubmit=\"Submit\" onClear=\"Clear\" maxLength=\"16\" text=\"\" valueState=\"null\">"
        "<glyph role=\"submit\" label=\"Find\" imagePng=\"89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c4890000000d49444154789c63e0329af61f0002ee01d2061b9b9e0000000049454e44ae426082\"/>"
        "<glyph role=\"clear\" label=\"Clear\" imagePng=\"89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c4890000000d49444154789c6338a160fe1f0004f2021f1a2e843b0000000049454e44ae426082\"/>"
        "</searchBox></group></tab></tabs></ribbon></customUI>";
    need(argc==2,"explicit absolute DLL argument");
    need(rune_example_open(&api,argv[1],msg,sizeof(msg))!=0,"shipped exact generated semantic loader");
    need(sizeof(expected)==sizeof(marker)&&api.rune_bridge_sdk_contract_v1(marker,(uint32_t)sizeof(marker))==RUNE_BRIDGE_OK&&memcmp(marker,expected,sizeof(marker))==0,"actual native contract digest matches generated C");
    host=api.rune_host_create(event,NULL);need(host!=NULL,"actual standalone headless owner");
    need(api.rune_bridge_load_tree(host,tree)==RUNE_BRIDGE_OK,"actual ribbon root");
    need(api.rune_bridge_ribbon_load_v1(host,"Ribbon",xml)==RUNE_BRIDGE_OK,"actual SearchBox schema import");
    readback(&api,host,before,(uint32_t)sizeof(before));
    need(strstr(before,"\"kind\":\"searchBox\"")!=NULL && strstr(before,"\"search_box\"")!=NULL &&
         strstr(before,"\"value_state\":\"null\"")!=NULL && strstr(before,"\"on_draft\":\"Draft\"")!=NULL &&
         strstr(before,"\"on_submit\":\"Submit\"")!=NULL && strstr(before,"\"on_clear\":\"Clear\"")!=NULL,"typed current SearchBox state");
    need(strstr(before,"\"submit\":{")!=NULL&&strstr(before,"\"clear\":{")!=NULL,"actual two authored glyph roles");
    need(api.rune_bridge_ribbon_patch_v1(host,"Ribbon","{\"controls\":[{\"id\":\"q\",\"search_box\":{\"text\":\"  exact ?  \",\"submit\":{\"width\":28},\"clear\":{\"tooltip\":\"Erase\"}}}]}")==RUNE_BRIDGE_OK,"silent named SearchBox patch");
    readback(&api,host,before,(uint32_t)sizeof(before));
    need(strstr(before,"\"text\":\"  exact ?  \"")!=NULL&&strstr(before,"\"value_state\":\"text\"")!=NULL&&strstr(before,"\"width\":28")!=NULL&&strstr(before,"\"tooltip\":\"Erase\"")!=NULL,"exact text and named glyph changes");
    invalid(&api,host,"{\"controls\":[{\"id\":\"q\",\"text\":\"legacy wrong\"}]}",before,after,(uint32_t)sizeof(after));
    invalid(&api,host,"{\"controls\":[{\"id\":\"q\",\"search_box\":{\"value_state\":\"null\"}}]}",before,after,(uint32_t)sizeof(after));
    invalid(&api,host,"{\"controls\":[{\"id\":\"q\",\"search_box\":{\"on_submit\":\"Alien\"}}]}",before,after,(uint32_t)sizeof(after));
    invalid(&api,host,"{\"controls\":[{\"id\":\"q\",\"search_box\":{\"text\":\"01234567890123456\"}}]}",before,after,(uint32_t)sizeof(after));
    need(api.rune_bridge_ribbon_patch_v1(host,"Ribbon","{\"controls\":[{\"id\":\"q\",\"search_box\":{\"text\":\"\",\"value_state\":\"null\"}}]}")==RUNE_BRIDGE_OK,"typed Null clear is distinct");
    readback(&api,host,before,(uint32_t)sizeof(before));
    need(strstr(before,"\"value_state\":\"null\"")!=NULL,"actual null readback");
    need(api.rune_bridge_ribbon_patch_v1(host,"Ribbon","{\"controls\":[{\"id\":\"q\",\"search_box\":{\"text\":\"\"}}]}")==RUNE_BRIDGE_OK,"typed explicit empty text");
    readback(&api,host,after,(uint32_t)sizeof(after));
    need(strstr(after,"\"value_state\":\"text\"")!=NULL&&strcmp(before,after)!=0,"actual distinct empty text readback");
    need(calls==0,"silent owner operations do not forge source action");
    need(api.rune_host_destroy(host)==RUNE_BRIDGE_OK,"exact owner destroyed before unload");
    rune_example_close(&api);need(api.module==NULL&&api.rune_bridge_ribbon_load_v1==NULL,"exact loader closure");
    (void)printf("PASS C11 SearchBox imported, typed readbacks and silent atomic owner patch; %u checks, %u callbacks\n",checks,calls);
    return 0;
}

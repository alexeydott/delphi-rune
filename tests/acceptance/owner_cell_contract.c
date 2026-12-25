#include "rune_bridge.h"
#include <stdalign.h>
#include <stddef.h>
_Static_assert(_Alignof(RuneTableCellClaimV1)==8,"claim align");
_Static_assert(_Alignof(RuneTableCellReplyV1)==8,"reply align");
#define MATCH(fn,t) _Static_assert(_Generic(&fn,t:1,default:0),"signature " #fn)
typedef int32_t (*get_fn)(RuneHost*,const char*,char*,uint32_t,uint32_t*);
typedef int32_t (*patch_fn)(RuneHost*,const char*,const char*,uint64_t*,uint64_t*);
typedef int32_t (*claim_fn)(RuneHost*,const char*,uint64_t,uint64_t,uint64_t,uint64_t,RuneTableCellClaimV1*,uint32_t);
typedef int32_t (*reply_fn)(RuneHost*,const char*,uint64_t,const char*,RuneTableCellReplyV1*,uint32_t);
MATCH(rune_bridge_table_cell_get_v1,get_fn);
MATCH(rune_bridge_table_cell_patch_v1,patch_fn);
MATCH(rune_bridge_table_cell_claim_v1,claim_fn);
MATCH(rune_bridge_table_cell_reply_v1,reply_fn);
int main(void){return 0;}

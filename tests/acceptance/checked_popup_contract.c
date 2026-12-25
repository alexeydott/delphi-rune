#include "rune_bridge.h"
#include <stdint.h>
_Static_assert(RUNE_EMBED_POPUP_DISMISS_INVALIDATED==0,"invalidated");
_Static_assert(RUNE_EMBED_POPUP_DISMISS_OUTSIDE_OBSERVED==1,"outside");
_Static_assert(RUNE_EMBED_POPUP_DISMISS_OWNER_DEACTIVATED==2,"deactivated");
typedef int32_t (RUNE_BRIDGE_CALL *ObservedDismiss)(uint64_t,uint32_t,uint64_t,uint64_t,uint64_t,uint32_t,uint32_t*);
ObservedDismiss observed_dismiss_signature(void){return rune_bridge_embed_popup_dismiss_v2;}

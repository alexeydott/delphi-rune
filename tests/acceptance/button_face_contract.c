#include "rune_bridge.h"
#include <stddef.h>
typedef int32_t (*patch_button_faces_fn)(RuneHost*, const uint8_t*, size_t);
_Static_assert(_Generic(&rune_bridge_patch_button_faces_v1, patch_button_faces_fn:1, default:0), "button-face native signature");
int main(void){return 0;}

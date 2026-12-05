shader_type spatial;
render_mode cull_back, fog_disabled;
// One shell of the elkhound's fur: single hairs out from the skin (see dog_coat.gdshaderinc).
#define SHELL
#include "res://shaders/dog_coat.gdshaderinc"

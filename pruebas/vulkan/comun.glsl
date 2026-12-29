// Lo que comparten las etapas. Cada variante de un sombreador se activa con una macro.
#extension GL_EXT_buffer_reference : require
#extension GL_ARB_shader_viewport_layer_array : enable

const float VUELTA = 6.2831853;
const int VISTAS = 16;

layout(buffer_reference, std430) buffer Datos { uint valores[]; };
layout(push_constant) uniform Constantes { Datos datos; };

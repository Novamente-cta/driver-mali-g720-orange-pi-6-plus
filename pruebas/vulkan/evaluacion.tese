#version 460
#extension GL_GOOGLE_include_directive : require
#include "comun.glsl"

#ifndef DOMINIO
#define DOMINIO triangles
#endif
#ifndef ESPACIADO
#define ESPACIADO equal_spacing
#endif
#ifdef PUNTO
layout(DOMINIO, ESPACIADO, ccw, point_mode) in;
#else
layout(DOMINIO, ESPACIADO, ccw) in;
#endif

layout(location = 0) in vec4 color_control[];
layout(location = 1) in vec4 vecino[];
layout(location = 2) patch in vec4 del_parche;
layout(location = 0) out vec4 color;
layout(location = 1) flat out uint identificador;

#ifdef RECORTE
out float gl_ClipDistance[2];
out float gl_CullDistance[1];
#endif

void main()
{
	vec3 peso = gl_TessCoord;
#ifdef CUADRADO
	peso = vec3((1.0 - peso.x) * (1.0 - peso.y), peso.x * (1.0 - peso.y), peso.y);
#endif
	gl_Position = peso.x * gl_in[0].gl_Position + peso.y * gl_in[1].gl_Position + peso.z * gl_in[2].gl_Position;
	color = 0.5 * (peso.x * color_control[0] + peso.y * color_control[1] + peso.z * vecino[1]) + 0.5 * del_parche;
	// Se calcula en cada vértice y se interpola: delata dónde quedaron y cómo se unieron.
	color.rgb *= 0.5 + 0.5 * cos(37.0 * peso.x + 23.0 * peso.y);
	identificador = uint(gl_PrimitiveID);
#ifdef PUNTO
	gl_PointSize = 1.0;
#endif
#ifdef RECORTE
	gl_ClipDistance[0] = 0.8 - peso.x;
	gl_ClipDistance[1] = 0.7 - peso.y;
	gl_CullDistance[0] = gl_PrimitiveID % 3 == 2 ? -1.0 : 1.0;
#endif
#ifdef ESCRIBE
	datos.valores[gl_PrimitiveID] = uint(gl_PrimitiveID) * 11u + 5u;
#endif
}

#version 460
#extension GL_GOOGLE_include_directive : require
#include "comun.glsl"

layout(triangles) in;
layout(triangle_strip, max_vertices = 9) out;

layout(location = 0) in vec4 color_vertice[];
layout(location = 1) flat in uint identificador_vertice[];
layout(location = 0) out vec4 color;
layout(location = 1) flat out uint identificador;

#ifdef RECORTE
out float gl_ClipDistance[1];
out float gl_CullDistance[5];
#endif

void emitir(vec4 posicion, vec4 tono, int numero)
{
	gl_Position = posicion;
	color = tono;
	identificador = identificador_vertice[0] + uint(numero);
	gl_PrimitiveID = gl_PrimitiveIDIn;
#ifdef VISTA
	gl_ViewportIndex = gl_PrimitiveIDIn % VISTAS;
#endif
#ifdef RECORTE
	gl_ClipDistance[0] = 0.6 - tono.r;
	for (int i = 0; i < 5; i++)
		gl_CullDistance[i] = i == gl_PrimitiveIDIn % 8 ? -1.0 : 1.0;
#endif
	EmitVertex();
}

void main()
{
	// Una tira de cinco vértices y, sólo en las primitivas pares, un triángulo aparte.
	vec4 medio = (gl_in[0].gl_Position + gl_in[1].gl_Position + gl_in[2].gl_Position) / 3.0;
	emitir(gl_in[0].gl_Position, color_vertice[0], 0);
	emitir(gl_in[1].gl_Position, color_vertice[1], 1);
	emitir(medio, vec4(1.0), 2);
	emitir(mix(gl_in[1].gl_Position, gl_in[2].gl_Position, 0.8), color_vertice[2], 3);
	emitir(gl_in[2].gl_Position, color_vertice[2], 4);
	EndPrimitive();

	if (gl_PrimitiveIDIn % 2 == 0) {
		for (int i = 0; i < 3; i++)
			emitir(mix(medio, gl_in[i].gl_Position, 0.4), vec4(1.0) - color_vertice[i], 5 + i);
		EndPrimitive();
	}
#ifdef ESCRIBE
	datos.valores[gl_PrimitiveIDIn] = uint(gl_PrimitiveIDIn) * 13u + 3u;
#endif
}

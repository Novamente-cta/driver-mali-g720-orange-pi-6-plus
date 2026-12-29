#version 460
#extension GL_GOOGLE_include_directive : require
#include "comun.glsl"
#ifdef MULTIVISTA
#extension GL_EXT_multiview : require
#endif

#ifdef MEDIA
layout(location = 0) out mediump vec4 color;
#else
layout(location = 0) out vec4 color;
#endif
layout(location = 1) flat out uint identificador;

#ifdef CAPTURA
layout(xfb_buffer = 0, xfb_stride = 16, xfb_offset = 0) out gl_PerVertex { vec4 gl_Position; };
#endif
#ifdef RECORTE
out float gl_ClipDistance[2];
out float gl_CullDistance[1];
#endif

const float CORRIMIENTO = 0.15;

void main()
{
	// Triángulos en una grilla de 4 x 4, con la orientación alternada y perspectiva.
	int triangulo = gl_VertexIndex / 3;
	int esquina = gl_VertexIndex % 3;
	if (triangulo % 2 == 1)
		esquina = 2 - esquina;
	float angulo = float(esquina) * VUELTA / 3.0 + 0.3 * float(triangulo) + 0.5 * float(gl_InstanceIndex);
	vec2 centro = vec2(triangulo % 4, triangulo / 4) * 0.5 - 0.75;
#ifdef MULTIVISTA
	centro += CORRIMIENTO * float(gl_ViewIndex);
#endif
#ifdef CORRIDO
	// Lo mismo que ve la segunda vista, dibujado sin multivista.
	centro += CORRIMIENTO;
#endif
	vec2 punto = centro + 0.3 * vec2(cos(angulo), sin(angulo));
	float w = 1.0 + 0.4 * float(esquina);

	gl_Position = vec4(punto * w, (0.1 + 0.05 * float(triangulo % 16)) * w, w);
	color = vec4(esquina == 0, esquina == 1, esquina == 2, 0.4);
	identificador = uint(gl_VertexIndex);
#ifdef LEJOS
	gl_Position.z = gl_Position.w;
#endif
#ifdef PUNTO
	gl_PointSize = 5.0;
#endif
#ifdef RECORTE
	gl_ClipDistance[0] = 0.7 - float(esquina);
	gl_ClipDistance[1] = punto.y - centro.y + 0.12;
	// Descarta entero uno de cada cinco triángulos; en los demás hay un vértice negativo.
	gl_CullDistance[0] = triangulo % 5 == 4 || esquina == 1 ? -1.0 : 1.0;
#endif
#ifdef ARISTA
	// Una columna de un píxel, justo sobre la arista que une los dos vértices negativos.
	vec2 pixel = vec2(8 * triangulo + 4, 20) + 0.5;
	pixel += vec2(esquina == 2, 80 * int(esquina == 1));
	gl_Position = vec4(pixel / 64.0 - 1.0, 0.5, 1.0);
	color = vec4(1.0, 0.5, 0.25, 0.4);
	gl_ClipDistance[0] = gl_ClipDistance[1] = 1.0;
	gl_CullDistance[0] = esquina == 2 ? 1.0 : -1.0;
#endif
#ifdef VISTA
	gl_ViewportIndex = triangulo % VISTAS;
#ifdef MULTIVISTA
	gl_ViewportIndex = (triangulo + 3 * gl_ViewIndex) % VISTAS;
#endif
#endif
#ifdef ESCRIBE
	datos.valores[gl_VertexIndex] = uint(gl_VertexIndex) * 7u + 1u;
#endif
}

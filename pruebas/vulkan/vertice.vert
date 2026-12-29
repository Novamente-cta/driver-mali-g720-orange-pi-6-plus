#version 460
#extension GL_GOOGLE_include_directive : require
#include "comun.glsl"

layout(location = 0) out vec4 color;
layout(location = 1) flat out uint identificador;

#ifdef CAPTURA
layout(xfb_buffer = 0, xfb_stride = 16, xfb_offset = 0) out gl_PerVertex { vec4 gl_Position; };
#endif
#ifdef RECORTE
out float gl_ClipDistance[2];
out float gl_CullDistance[1];
#endif

void main()
{
	// Triángulos en una grilla de 4 x 4, con la orientación alternada y perspectiva.
	int triangulo = gl_VertexIndex / 3;
	int esquina = gl_VertexIndex % 3;
	if (triangulo % 2 == 1)
		esquina = 2 - esquina;
	float angulo = float(esquina) * VUELTA / 3.0 + 0.3 * float(triangulo) + 0.5 * float(gl_InstanceIndex);
	vec2 centro = vec2(triangulo % 4, triangulo / 4) * 0.5 - 0.75;
	vec2 punto = centro + 0.3 * vec2(cos(angulo), sin(angulo));
	float w = 1.0 + 0.4 * float(esquina);

	gl_Position = vec4(punto * w, (0.1 + 0.05 * float(triangulo % 16)) * w, w);
	color = vec4(esquina == 0, esquina == 1, esquina == 2, 0.4);
	identificador = uint(gl_VertexIndex);
#ifdef PUNTO
	gl_PointSize = 5.0;
#endif
#ifdef RECORTE
	gl_ClipDistance[0] = 0.7 - float(esquina);
	gl_ClipDistance[1] = punto.y - centro.y + 0.12;
	// Descarta entero uno de cada cinco triángulos; en los demás hay un vértice negativo.
	gl_CullDistance[0] = triangulo % 5 == 4 || esquina == 1 ? -1.0 : 1.0;
#endif
#ifdef VISTA
	gl_ViewportIndex = triangulo % VISTAS;
#endif
#ifdef ESCRIBE
	datos.valores[gl_VertexIndex] = uint(gl_VertexIndex) * 7u + 1u;
#endif
}

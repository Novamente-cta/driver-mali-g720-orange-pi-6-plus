#version 460
#ifdef MEDIA
precision highp float;
precision highp int;
layout(location = 0) in mediump vec4 color;
#else
layout(location = 0) in vec4 color;
#endif
#ifndef SIN_IDENTIFICADOR
layout(location = 1) flat in uint identificador;
#endif
layout(location = 0) out vec4 salida;

#ifdef RECORTE
in float gl_ClipDistance[2];
in float gl_CullDistance[1];
#endif

void main()
{
	float matiz = 1.0;
#ifndef SIN_IDENTIFICADOR
	matiz = 0.6 + 0.1 * float(identificador % 5u);
#endif
#ifdef PRIMITIVA
	matiz = 0.5 + 0.1 * float(gl_PrimitiveID % 6);
#endif
#ifdef VISTA
	matiz = 0.4 + 0.6 * float(gl_ViewportIndex) / 15.0;
#endif
#ifdef RECORTE
	matiz = 0.5 + 0.5 * clamp(gl_ClipDistance[0], 0.0, 1.0) * abs(gl_CullDistance[0]);
#endif
	salida = vec4(color.rgb * matiz, color.a);
}

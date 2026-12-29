#version 460
layout(vertices = 3) out;

layout(location = 0) in vec4 color[];
layout(location = 0) out vec4 color_control[];
layout(location = 1) out vec4 vecino[];
layout(location = 2) patch out vec4 del_parche;

#ifndef NIVEL
#define NIVEL 5.3
#endif

void main()
{
	gl_out[gl_InvocationID].gl_Position = gl_in[gl_InvocationID].gl_Position;
	color_control[gl_InvocationID] = color[gl_InvocationID];
	barrier();
	// Lee lo que escribieron las otras invocaciones del parche.
	vecino[gl_InvocationID] = color_control[(gl_InvocationID + 1) % 3];
	if (gl_InvocationID == 0) {
		float extra = float(gl_PrimitiveID % 4);
		del_parche = vec4(extra / 3.0, 0.5, 1.0 - extra / 3.0, 1.0);
		gl_TessLevelOuter[0] = NIVEL + extra;
		gl_TessLevelOuter[1] = NIVEL;
		gl_TessLevelOuter[2] = NIVEL + 1.0;
		gl_TessLevelOuter[3] = NIVEL + 2.0;
		gl_TessLevelInner[0] = NIVEL + 1.5;
		gl_TessLevelInner[1] = NIVEL;
	}
}

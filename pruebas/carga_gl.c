// SPDX-License-Identifier: MIT
/*
 * Carga de OpenGL ES sin ventana, con verificación de la imagen.
 *
 * Cada proceso abre su propio contexto en la GPU, dibuja ráfagas de cuadros y
 * descansa entre ellas. Los descansos importan: obligan a apagar y prender los
 * núcleos, que es cuando esta GPU se colgaba. Todos los cuadros son iguales, así
 * que cualquier diferencia respecto del primero es memoria corrupta.
 *
 *   carga_gl <procesos> <segundos> [descanso máximo en ms]
 *
 * Sale con 0 si todo coincidió, 1 si hubo corrupción o errores y 3 si la GPU se
 * reinició durante la prueba (el proceso perdió su contexto).
 */
#define _GNU_SOURCE
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl31.h>
#include <GLES2/gl2ext.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

enum { LADO = 1024, CUADROS_POR_RAFAGA = 4, PROCESOS_MAXIMOS = 64 };
enum resultado { BIEN = 0, CORRUPTO = 1, REINICIO = 3 };

static const char *const VERTICES =
	"#version 310 es\n"
	"void main() {\n"
	"  vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2);\n"
	"  gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0);\n"
	"}\n";

static const char *const FRAGMENTOS =
	"#version 310 es\n"
	"precision highp float;\n"
	"precision highp int;\n"
	"uniform highp sampler2D textura;\n"
	"out vec4 color;\n"
	"void main() {\n"
	"  uvec2 p = uvec2(gl_FragCoord.xy);\n"
	"  uint h = p.x * 1973u + p.y * 9277u + 26699u;\n"
	"  vec4 suma = vec4(0.0);\n"
	"  for (int i = 0; i < 48; i++) {\n"
	"    h ^= h << 13; h ^= h >> 17; h ^= h << 5;\n"
	"    suma += texelFetch(textura, ivec2(h & 255u, (h >> 8) & 255u), 0);\n"
	"  }\n"
	"  color = fract(suma + vec4(float(h & 255u) / 255.0));\n"
	"}\n";

static double ahora(void)
{
	struct timespec t;

	clock_gettime(CLOCK_MONOTONIC, &t);
	return (double)t.tv_sec + (double)t.tv_nsec / 1e9;
}

static void morir(const char *que)
{
	fprintf(stderr, "[%d] %s (EGL 0x%x)\n", getpid(), que, eglGetError());
	_exit(CORRUPTO);
}

static GLuint compilar(GLenum tipo, const char *fuente)
{
	GLuint s = glCreateShader(tipo);
	GLint ok = 0;

	glShaderSource(s, 1, &fuente, NULL);
	glCompileShader(s);
	glGetShaderiv(s, GL_COMPILE_STATUS, &ok);
	if (!ok)
		morir("el sombreador no compiló");
	return s;
}

static void abrir_contexto(void)
{
	static const EGLint config[] = { EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT,
					 EGL_SURFACE_TYPE, 0, EGL_NONE };
	static const EGLint contexto[] = {
		EGL_CONTEXT_MAJOR_VERSION, 3, EGL_CONTEXT_MINOR_VERSION, 1,
		EGL_CONTEXT_OPENGL_RESET_NOTIFICATION_STRATEGY, EGL_LOSE_CONTEXT_ON_RESET,
		EGL_NONE };
	EGLDisplay d = eglGetPlatformDisplay(EGL_PLATFORM_SURFACELESS_MESA,
					     EGL_DEFAULT_DISPLAY, NULL);
	EGLConfig c;
	EGLint n = 0;
	EGLContext x;

	if (!eglInitialize(d, NULL, NULL) || !eglBindAPI(EGL_OPENGL_ES_API) ||
	    !eglChooseConfig(d, config, &c, 1, &n) || n < 1)
		morir("no se pudo iniciar EGL");
	x = eglCreateContext(d, c, EGL_NO_CONTEXT, contexto);
	if (x == EGL_NO_CONTEXT || !eglMakeCurrent(d, EGL_NO_SURFACE, EGL_NO_SURFACE, x))
		morir("no se pudo crear el contexto");
	if (strstr((const char *)glGetString(GL_RENDERER), "llvmpipe"))
		morir("está dibujando el procesador, no la GPU");
}

static GLuint preparar_textura(void)
{
	static uint32_t puntos[256 * 256];
	uint32_t h = 2463534242u;
	GLuint t;

	for (size_t i = 0; i < 256 * 256; i++) {
		h ^= h << 13; h ^= h >> 17; h ^= h << 5;
		puntos[i] = h;
	}
	glGenTextures(1, &t);
	glBindTexture(GL_TEXTURE_2D, t);
	glTexStorage2D(GL_TEXTURE_2D, 1, GL_RGBA8, 256, 256);
	glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 256, 256, GL_RGBA, GL_UNSIGNED_BYTE, puntos);
	return t;
}

static uint64_t huella(const uint32_t *p, size_t n)
{
	uint64_t h = 14695981039346656037ull;

	for (size_t i = 0; i < n; i++)
		h = (h ^ p[i]) * 1099511628211ull;
	return h;
}

static enum resultado trabajar(double hasta, unsigned int descanso_ms, unsigned int semilla,
			       unsigned long *cuadros)
{
	PFNGLGETGRAPHICSRESETSTATUSEXTPROC estado;
	uint32_t *imagen = malloc((size_t)LADO * LADO * sizeof(*imagen));
	uint64_t esperada = 0;
	GLuint programa, destino, salida, vao;

	if (!imagen)
		morir("sin memoria");
	abrir_contexto();
	estado = (PFNGLGETGRAPHICSRESETSTATUSEXTPROC)eglGetProcAddress("glGetGraphicsResetStatusEXT");
	programa = glCreateProgram();
	glAttachShader(programa, compilar(GL_VERTEX_SHADER, VERTICES));
	glAttachShader(programa, compilar(GL_FRAGMENT_SHADER, FRAGMENTOS));
	glLinkProgram(programa);
	glUseProgram(programa);

	glGenTextures(1, &salida);
	glBindTexture(GL_TEXTURE_2D, salida);
	glTexStorage2D(GL_TEXTURE_2D, 1, GL_RGBA8, LADO, LADO);
	glGenFramebuffers(1, &destino);
	glBindFramebuffer(GL_FRAMEBUFFER, destino);
	glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, salida, 0);
	preparar_textura();
	glGenVertexArrays(1, &vao);
	glBindVertexArray(vao);
	glViewport(0, 0, LADO, LADO);

	while (ahora() < hasta) {
		uint64_t obtenida;

		for (int i = 0; i < CUADROS_POR_RAFAGA; i++) {
			glClear(GL_COLOR_BUFFER_BIT);
			glDrawArrays(GL_TRIANGLES, 0, 3);
			glFlush();
		}
		glReadPixels(0, 0, LADO, LADO, GL_RGBA, GL_UNSIGNED_BYTE, imagen);
		if (estado && estado() != GL_NO_ERROR)
			return REINICIO;
		if (glGetError() != GL_NO_ERROR)
			morir("OpenGL informó un error");

		obtenida = huella(imagen, (size_t)LADO * LADO);
		if (!esperada)
			esperada = obtenida;
		if (obtenida != esperada) {
			fprintf(stderr, "[%d] imagen corrupta en el cuadro %lu\n", getpid(), *cuadros);
			return CORRUPTO;
		}
		*cuadros += CUADROS_POR_RAFAGA;
		if (descanso_ms)
			usleep((useconds_t)(rand_r(&semilla) % (descanso_ms * 1000)));
	}
	free(imagen);
	return BIEN;
}

int main(int argc, char **argv)
{
	int procesos = argc > 1 ? atoi(argv[1]) : 0;
	double segundos = argc > 2 ? atof(argv[2]) : 0;
	unsigned int descanso_ms = argc > 3 ? (unsigned int)atoi(argv[3]) : 0;
	int corruptos = 0, reinicios = 0, estado;
	double hasta = ahora() + segundos;

	if (procesos < 1 || procesos > PROCESOS_MAXIMOS || segundos <= 0) {
		fprintf(stderr, "uso: %s <procesos> <segundos> [descanso máximo en ms]\n", argv[0]);
		return 2;
	}
	for (int i = 0; i < procesos; i++) {
		pid_t hijo = fork();

		if (hijo < 0) {
			perror("fork");
			return 2;
		}
		if (hijo == 0) {
			unsigned long cuadros = 0;
			enum resultado r = trabajar(hasta, descanso_ms, (unsigned int)i + 1, &cuadros);

			printf("proceso %d: %lu cuadros, %.0f por segundo\n", i, cuadros,
			       (double)cuadros / segundos);
			fflush(stdout);
			_exit(r);
		}
	}
	while (wait(&estado) > 0) {
		if (WIFEXITED(estado) && WEXITSTATUS(estado) == REINICIO)
			reinicios++;
		else if (!WIFEXITED(estado) || WEXITSTATUS(estado) != BIEN)
			corruptos++;
	}
	printf("resultado: %d procesos, %d con fallas, %d perdieron la GPU por un reinicio\n",
	       procesos, corruptos, reinicios);
	return corruptos ? CORRUPTO : reinicios ? REINICIO : BIEN;
}

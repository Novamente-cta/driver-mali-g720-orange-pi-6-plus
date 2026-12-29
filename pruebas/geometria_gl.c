// SPDX-License-Identifier: MIT
/*
 * Mucha geometría en una sola pasada, con verificación de la imagen.
 *
 * La GPU guarda los triángulos ya transformados en memoria que el kernel le va
 * dando. Cuando se agota, tiene que dibujar lo que juntó, liberar y seguir. Esta
 * prueba dibuja la misma escena de dos maneras, de a pocos objetos y toda junta,
 * y las dos imágenes tienen que ser iguales.
 *
 *   geometria_gl <objetos> <divisiones por esfera> <cuadros> [muestras por punto]
 *
 * Sale con 0 si coincidieron, 1 si hubo diferencias o errores y 3 si la GPU
 * perdió el contexto.
 */
#define _GNU_SOURCE
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl31.h>
#include <GLES2/gl2ext.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

enum { LADO = 1024, OBJETOS_POR_TANDA = 25, COLUMNAS = 50, VERTICES_POR_CELDA = 6 };
enum resultado { BIEN = 0, DISTINTA = 1, USO = 2, REINICIO = 3 };

static const char *const VERTICES =
	"#version 310 es\n"
	"uniform vec4 lugar;\n"
	"uniform int divisiones;\n"
	"out vec3 punto;\n"
	"void main() {\n"
	"  int celda = gl_VertexID / 6, esquina = gl_VertexID % 6;\n"
	"  int dx = (esquina == 1 || esquina == 3 || esquina == 4) ? 1 : 0;\n"
	"  int dy = (esquina == 2 || esquina == 4 || esquina == 5) ? 1 : 0;\n"
	"  float a = float(celda % divisiones + dx) / float(divisiones) * 6.2831853;\n"
	"  float b = float(celda / divisiones + dy) / float(divisiones) * 3.1415927;\n"
	"  punto = vec3(cos(a) * sin(b), cos(b), sin(a) * sin(b));\n"
	"  gl_Position = vec4(punto.xy * lugar.z + lugar.xy, punto.z * 0.05, 1.0);\n"
	"}\n";

static const char *const FRAGMENTOS =
	"#version 310 es\n"
	"precision highp float;\n"
	"in vec3 punto;\n"
	"out vec4 color;\n"
	"void main() { color = vec4(floor(punto * 4.0) / 8.0 + 0.5, 1.0); }\n";

static PFNGLGETGRAPHICSRESETSTATUSEXTPROC estado_gpu;

static void morir(const char *que)
{
	fprintf(stderr, "%s (EGL 0x%x)\n", que, eglGetError());
	exit(DISTINTA);
}

static double ahora(void)
{
	struct timespec t;

	clock_gettime(CLOCK_MONOTONIC, &t);
	return (double)t.tv_sec + (double)t.tv_nsec / 1e9;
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
	estado_gpu = (PFNGLGETGRAPHICSRESETSTATUSEXTPROC)
		eglGetProcAddress("glGetGraphicsResetStatusEXT");
}

/* Con varias muestras se dibuja en «destino» y se lee de «resuelto». */
static GLuint destino, resuelto;

static void crear_capa(GLenum formato, GLenum lugar, int muestras)
{
	GLuint capa;

	glGenRenderbuffers(1, &capa);
	glBindRenderbuffer(GL_RENDERBUFFER, capa);
	glRenderbufferStorageMultisample(GL_RENDERBUFFER, muestras, formato, LADO, LADO);
	glFramebufferRenderbuffer(GL_FRAMEBUFFER, lugar, GL_RENDERBUFFER, capa);
}

static void crear_destino(int muestras)
{
	GLuint vao;

	glGenFramebuffers(1, &resuelto);
	glBindFramebuffer(GL_FRAMEBUFFER, resuelto);
	crear_capa(GL_RGBA8, GL_COLOR_ATTACHMENT0, 0);
	glGenFramebuffers(1, &destino);
	glBindFramebuffer(GL_FRAMEBUFFER, destino);
	crear_capa(GL_RGBA8, GL_COLOR_ATTACHMENT0, muestras);
	crear_capa(GL_DEPTH_COMPONENT24, GL_DEPTH_ATTACHMENT, muestras);
	if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE)
		morir("no se pudo crear el destino");
	glGenVertexArrays(1, &vao);
	glBindVertexArray(vao);
	glViewport(0, 0, LADO, LADO);
	glEnable(GL_DEPTH_TEST);
}

/* Pinta todo de otro color: si el dibujo siguiente se pierde, no queda a la vista el anterior. */
static void borrar_rastros(void)
{
	const GLuint capas[] = { resuelto, destino };

	glClearColor(1.0f, 0.0f, 1.0f, 1.0f);
	for (size_t i = 0; i < sizeof(capas) / sizeof(capas[0]); i++) {
		glBindFramebuffer(GL_FRAMEBUFFER, capas[i]);
		glClear(GL_COLOR_BUFFER_BIT);
	}
	glClearColor(0.0f, 0.0f, 0.0f, 0.0f);
	glFinish();
}

/* Dibuja la escena y termina la pasada cada «tanda» objetos. */
static void dibujar(int objetos, int divisiones, int tanda, GLint lugar, uint32_t *imagen)
{
	int filas = (objetos + COLUMNAS - 1) / COLUMNAS;

	borrar_rastros();
	glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
	for (int i = 0; i < objetos; i++) {
		glUniform4f(lugar, ((float)(i % COLUMNAS) + 0.5f) * 2.0f / COLUMNAS - 1.0f,
			    ((float)(i / COLUMNAS) + 0.5f) * 2.0f / (float)filas - 1.0f, 0.03f, 0.0f);
		glDrawArrays(GL_TRIANGLES, 0, divisiones * divisiones * VERTICES_POR_CELDA);
		if ((i + 1) % tanda == 0)
			glFinish();
	}
	glBindFramebuffer(GL_DRAW_FRAMEBUFFER, resuelto);
	glBlitFramebuffer(0, 0, LADO, LADO, 0, 0, LADO, LADO, GL_COLOR_BUFFER_BIT, GL_NEAREST);
	glBindFramebuffer(GL_READ_FRAMEBUFFER, resuelto);
	glReadPixels(0, 0, LADO, LADO, GL_RGBA, GL_UNSIGNED_BYTE, imagen);
	glBindFramebuffer(GL_FRAMEBUFFER, destino);
	if (estado_gpu && estado_gpu() != GL_NO_ERROR) {
		fprintf(stderr, "la GPU perdió el contexto (%s)\n",
			tanda == objetos ? "toda junta" : "de a tandas");
		exit(REINICIO);
	}
	if (glGetError() != GL_NO_ERROR)
		morir("OpenGL informó un error");
}

int main(int argc, char **argv)
{
	int objetos = argc > 1 ? atoi(argv[1]) : 0;
	int divisiones = argc > 2 ? atoi(argv[2]) : 0;
	int cuadros = argc > 3 ? atoi(argv[3]) : 0;
	int muestras = argc > 4 ? atoi(argv[4]) : 0;
	const size_t puntos = (size_t)LADO * LADO;
	uint32_t *esperada = malloc(puntos * sizeof(*esperada));
	uint32_t *obtenida = malloc(puntos * sizeof(*obtenida));
	size_t distintos = 0;
	GLuint programa;
	GLint lugar;
	double inicio;

	if (objetos < 1 || divisiones < 1 || cuadros < 1) {
		fprintf(stderr, "uso: %s <objetos> <divisiones por esfera> <cuadros> [muestras]\n", argv[0]);
		return USO;
	}
	if (!esperada || !obtenida)
		morir("sin memoria");
	abrir_contexto();
	crear_destino(muestras);
	programa = glCreateProgram();
	glAttachShader(programa, compilar(GL_VERTEX_SHADER, VERTICES));
	glAttachShader(programa, compilar(GL_FRAGMENT_SHADER, FRAGMENTOS));
	glLinkProgram(programa);
	glUseProgram(programa);
	lugar = glGetUniformLocation(programa, "lugar");
	glUniform1i(glGetUniformLocation(programa, "divisiones"), divisiones);

	dibujar(objetos, divisiones, OBJETOS_POR_TANDA, lugar, esperada);
	inicio = ahora();
	for (int c = 0; c < cuadros; c++) {
		dibujar(objetos, divisiones, objetos, lugar, obtenida);
		for (size_t i = 0; i < puntos; i++)
			distintos += esperada[i] != obtenida[i];
	}
	printf("%s: %d objetos, %d vértices por cuadro, %.0f ms por cuadro, %zu puntos distintos\n",
	       distintos ? "MAL" : "BIEN", objetos,
	       objetos * divisiones * divisiones * VERTICES_POR_CELDA,
	       (ahora() - inicio) * 1000.0 / cuadros, distintos);
	free(esperada);
	free(obtenida);
	return distintos ? DISTINTA : BIEN;
}

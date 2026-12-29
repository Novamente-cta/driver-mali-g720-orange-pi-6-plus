/* Dibuja los mismos casos en la GPU y en llvmpipe, el Vulkan por CPU de Mesa, y compara los
 * píxeles y lo que cada sombreador escribió en memoria.
 *
 *   comparar [-d <texto>] [-l] [caso...]
 *
 * -d elige el dispositivo a probar por parte de su nombre (por defecto, "Mali"); -l lista los casos.
 * Sale con 0 si todos coinciden, 1 si alguno difiere y 2 si no se pudo probar.
 */
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <vulkan/vulkan.h>

#include "codigo.inc"

enum {
	LADO = 128,
	CAPAS = 2,
	VISTAS = 16,
	VERTICES = 48,
	BYTES_BUFER = 1 << 20,
	/* Dónde va cada cosa dentro del búfer */
	EN_ESCRITURAS = 0,
	BYTES_ESCRITURAS = 4096,
	EN_CAPTURA = 4096,
	BYTES_CAPTURA = 64 << 10,
	EN_INDICES = 256 << 10,
	EN_DIBUJOS = 300 << 10,
	EN_CONTEO = 310 << 10,
	EN_CONDICION = 311 << 10,
	EN_IMAGEN = 512 << 10,
	FILAS = LADO * CAPAS,
	BYTES_IMAGEN = LADO * FILAS * 4,
	REINICIO = 0xffff,
};

/* La interpolación y la conversión a 8 bits no son iguales en los dos. */
static const int TOLERANCIA = 10;
static const uint64_t ESPERA_NS = 10000000000ull;

static const struct {
	const char *nombre;
	const uint32_t *codigo;
	size_t bytes;
} SOMBREADORES[] = {
#include "lista.inc"
};

enum modo_dibujo { DIRECTO, INDEXADO, INDIRECTO, CON_CONTEO, INDEXADO_INDIRECTO };

struct caso {
	const char *nombre, *vs, *tcs, *tes, *gs, *fs;
	enum modo_dibujo dibujo;
	VkPolygonMode poligono;
	VkCullModeFlags descarte;
	bool tira, puntos, captura, alfa_a_uno, sin_enlazar, invertida, multivista, sesgo;
	bool compara_datos;
	/* 0: sin condición. Si no, el valor de la condición más uno. */
	int condicion;
	int instancias;
	/* llvmpipe dibuja todas las vistas en la primera capa cuando hay distancias de recorte. Si están,
	 * la referencia se arma capa por capa, sin multivista, con el sombreador de cada una.
	 */
	const char *vs_capas[CAPAS];
};

static const struct caso CASOS[] = {
	{"triangulos", "vs", .fs = "fs"},
	{"puntos", "vs_punto", .fs = "fs", .puntos = true},
	{"tira-con-reinicio", "vs", .fs = "fs", .tira = true, .dibujo = INDEXADO},
	{"geometria", "vs", .gs = "gs", .fs = "fs"},
	{"geometria-instancias", "vs", .gs = "gs", .fs = "fs", .instancias = 3},
	{"geometria-indexada", "vs", .gs = "gs", .fs = "fs", .dibujo = INDEXADO},
	{"geometria-tira", "vs", .gs = "gs", .fs = "fs", .tira = true, .dibujo = INDEXADO},
	{"geometria-indirecta", "vs", .gs = "gs", .fs = "fs", .dibujo = INDIRECTO},
	{"geometria-conteo", "vs", .gs = "gs", .fs = "fs", .dibujo = CON_CONTEO},
	{"geometria-indexada-indirecta", "vs", .gs = "gs", .fs = "fs", .dibujo = INDEXADO_INDIRECTO},
	{"geometria-descarte", "vs", .gs = "gs", .fs = "fs", .descarte = VK_CULL_MODE_BACK_BIT},
	{"geometria-primitiva", "vs", .gs = "gs", .fs = "fs_primitiva"},
	{"teselado", "vs", "tcs", "tes", .fs = "fs"},
	{"teselado-nivel-1", "vs", "tcs_1", "tes", .fs = "fs"},
	{"teselado-nivel-64", "vs", "tcs_64", "tes", .fs = "fs"},
	{"teselado-impar", "vs", "tcs", "tes_impar", .fs = "fs"},
	{"teselado-par", "vs", "tcs", "tes_par", .fs = "fs"},
	{"teselado-cuadrado", "vs", "tcs", "tes_cuadrado", .fs = "fs"},
	{"teselado-cuadrado-par", "vs", "tcs", "tes_cuadrado_par", .fs = "fs"},
	{"teselado-lineas", "vs", "tcs", "tes_linea", .fs = "fs"},
	{"teselado-puntos", "vs", "tcs", "tes_punto", .fs = "fs"},
	{"teselado-descarte", "vs", "tcs", "tes", .fs = "fs", .descarte = VK_CULL_MODE_BACK_BIT},
	{"teselado-indexado", "vs", "tcs", "tes", .fs = "fs", .dibujo = INDEXADO},
	{"teselado-indirecto", "vs", "tcs", "tes", .fs = "fs", .dibujo = INDIRECTO, .instancias = 2},
	{"teselado-conteo", "vs", "tcs", "tes", .fs = "fs", .dibujo = CON_CONTEO},
	{"teselado-geometria", "vs", "tcs", "tes", "gs", "fs"},
	{"captura", "vs_captura", .fs = "fs", .captura = true, .compara_datos = true},
	{"recorte", "vs_recorte", .fs = "fs"},
	{"recorte-leido", "vs_recorte", .fs = "fs_recorte"},
	{"recorte-sin-enlazar", "vs_recorte", .fs = "fs", .sin_enlazar = true},
	{"recorte-teselado", "vs", "tcs", "tes_recorte", .fs = "fs"},
	{"recorte-geometria", "vs", .gs = "gs_recorte", .fs = "fs"},
	{"vistas-vertice", "vs_vista", .fs = "fs_vista"},
	{"vistas-geometria", "vs", .gs = "gs_vista", .fs = "fs_vista"},
	{"vistas-sin-enlazar", "vs", .gs = "gs_vista", .fs = "fs_vista", .sin_enlazar = true},
	{"lineas", "vs", .fs = "fs", .poligono = VK_POLYGON_MODE_LINE},
	{"lineas-descarte", "vs", .fs = "fs", .poligono = VK_POLYGON_MODE_LINE, .descarte = VK_CULL_MODE_BACK_BIT},
	{"lineas-descarte-invertida", "vs", .fs = "fs", .poligono = VK_POLYGON_MODE_LINE,
	 .descarte = VK_CULL_MODE_FRONT_BIT, .invertida = true},
	{"lineas-primitiva", "vs", .fs = "fs_primitiva", .poligono = VK_POLYGON_MODE_LINE},
	{"lineas-geometria", "vs", .gs = "gs", .fs = "fs", .poligono = VK_POLYGON_MODE_LINE},
	{"lineas-teselado", "vs", "tcs", "tes", .fs = "fs", .poligono = VK_POLYGON_MODE_LINE},
	{"lineas-recorte", "vs_recorte", .fs = "fs", .poligono = VK_POLYGON_MODE_LINE},
	{"lineas-recorte-teselado", "vs", "tcs", "tes_recorte", .fs = "fs", .poligono = VK_POLYGON_MODE_LINE},
	{"lineas-recorte-geometria", "vs", .gs = "gs_recorte", .fs = "fs", .poligono = VK_POLYGON_MODE_LINE},
	{"puntos-poligono", "vs_punto", .fs = "fs", .poligono = VK_POLYGON_MODE_POINT},
	{"escribe-vertice", "vs_escribe", .fs = "fs", .compara_datos = true},
	{"escribe-teselado", "vs", "tcs", "tes_escribe", .fs = "fs", .compara_datos = true},
	{"escribe-geometria", "vs", .gs = "gs_escribe", .fs = "fs", .compara_datos = true},
	{"vistas-lejos-con-sesgo", "vs_vista_lejos", .fs = "fs_vista", .sesgo = true},
	{"recorte-en-la-arista", "vs_arista", .fs = "fs"},
	{"precision-media", "vs_media", .fs = "fs_media"},
	{"precision-media-lineas", "vs_media", .fs = "fs_media", .poligono = VK_POLYGON_MODE_LINE},
	{"precision-media-escribe", "vs_media_escribe", .fs = "fs_media", .compara_datos = true},
	{"multivista", "vs_multivista", .fs = "fs", .multivista = true},
	{"multivista-recorte", "vs_multivista_recorte", .fs = "fs_recorte", .multivista = true,
	 .vs_capas = {"vs_recorte", "vs_recorte_corrido"}},
	{"multivista-vistas", "vs_multivista_vista", .fs = "fs_vista", .multivista = true},
	{"multivista-escribe", "vs_multivista_escribe", .fs = "fs", .multivista = true, .compara_datos = true},
	{"alfa-a-uno", "vs", .fs = "fs", .alfa_a_uno = true},
	{"condicion-verdadera", "vs", "tcs", "tes", "gs", "fs", .condicion = 2},
	{"condicion-falsa", "vs", "tcs", "tes", "gs", "fs", .condicion = 1},
};

#define CANTIDAD(x) (sizeof(x) / sizeof((x)[0]))
#define FUNCIONES(F)                                                                                                   \
	F(CmdBeginTransformFeedbackEXT)                                                                                \
	F(CmdEndTransformFeedbackEXT)                                                                                  \
	F(CmdBindTransformFeedbackBuffersEXT)                                                                          \
	F(CmdBeginConditionalRenderingEXT)                                                                             \
	F(CmdEndConditionalRenderingEXT)

struct dispositivo {
	VkPhysicalDeviceProperties propiedades;
	VkPhysicalDevice fisico;
	VkDevice logico;
	VkQueue cola;
	VkCommandPool ordenes;
	VkPipelineLayout disposicion;
	VkBuffer bufer;
	VkDeviceMemory memoria_bufer, memoria_imagen;
	VkDeviceAddress direccion;
	uint8_t *mapa;
	VkImage imagen;
	VkImageView vista;
#define F(nombre) PFN_vk##nombre nombre;
	FUNCIONES(F)
#undef F
};

struct resultado {
	uint8_t imagen[BYTES_IMAGEN];
	uint8_t datos[BYTES_ESCRITURAS + BYTES_CAPTURA];
};

static void verificar(VkResult resultado, const char *que)
{
	if (resultado == VK_SUCCESS)
		return;
	fprintf(stderr, "ERROR: %s devolvió %d\n", que, resultado);
	exit(2);
}
#define OK(llamada) verificar((llamada), #llamada)

static uint32_t tipo_de_memoria(const struct dispositivo *d, uint32_t posibles, VkMemoryPropertyFlags pedidas)
{
	VkPhysicalDeviceMemoryProperties memoria;
	vkGetPhysicalDeviceMemoryProperties(d->fisico, &memoria);
	for (uint32_t i = 0; i < memoria.memoryTypeCount; i++) {
		if ((posibles & (1u << i)) && (memoria.memoryTypes[i].propertyFlags & pedidas) == pedidas)
			return i;
	}
	fprintf(stderr, "ERROR: no hay memoria con las propiedades %#x\n", pedidas);
	exit(2);
}

static void crear_logico(struct dispositivo *d)
{
	static const char *const EXTENSIONES[] = {
		"VK_EXT_transform_feedback",
		"VK_EXT_conditional_rendering",
		"VK_KHR_pipeline_library",
		"VK_EXT_graphics_pipeline_library",
	};
	VkPhysicalDeviceConditionalRenderingFeaturesEXT condicional = {
		VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_CONDITIONAL_RENDERING_FEATURES_EXT};
	VkPhysicalDeviceGraphicsPipelineLibraryFeaturesEXT partes = {
		VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_GRAPHICS_PIPELINE_LIBRARY_FEATURES_EXT, &condicional};
	VkPhysicalDeviceTransformFeedbackFeaturesEXT captura = {
		VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_TRANSFORM_FEEDBACK_FEATURES_EXT, &partes};
	VkPhysicalDeviceVulkan13Features v13 = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES, &captura};
	VkPhysicalDeviceVulkan12Features v12 = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES, &v13};
	VkPhysicalDeviceVulkan11Features v11 = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_1_FEATURES, &v12};
	VkPhysicalDeviceFeatures2 funciones = {VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2, &v11};
	vkGetPhysicalDeviceFeatures2(d->fisico, &funciones);

	const struct {
		const char *nombre;
		VkBool32 valor;
	} pedidas[] = {
		{"tessellationShader", funciones.features.tessellationShader},
		{"geometryShader", funciones.features.geometryShader},
		{"transformFeedback", captura.transformFeedback},
		{"multiview", v11.multiview},
		{"shaderClipDistance", funciones.features.shaderClipDistance},
		{"shaderCullDistance", funciones.features.shaderCullDistance},
		{"multiViewport", funciones.features.multiViewport},
		{"shaderOutputViewportIndex", v12.shaderOutputViewportIndex},
		{"fillModeNonSolid", funciones.features.fillModeNonSolid},
		{"vertexPipelineStoresAndAtomics", funciones.features.vertexPipelineStoresAndAtomics},
		{"alphaToOne", funciones.features.alphaToOne},
		{"drawIndirectCount", v12.drawIndirectCount},
		{"conditionalRendering", condicional.conditionalRendering},
		{"graphicsPipelineLibrary", partes.graphicsPipelineLibrary},
	};
	bool completo = true;
	for (size_t i = 0; i < CANTIDAD(pedidas); i++) {
		if (!pedidas[i].valor) {
			fprintf(stderr, "ERROR: %s no tiene %s\n", d->propiedades.deviceName, pedidas[i].nombre);
			completo = false;
		}
	}
	if (!completo)
		exit(2);

	const float prioridad = 1.0f;
	const VkDeviceQueueCreateInfo cola = {VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO, .queueCount = 1,
					      .pQueuePriorities = &prioridad};
	const VkDeviceCreateInfo info = {
		VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,
		&funciones,
		.queueCreateInfoCount = 1,
		.pQueueCreateInfos = &cola,
		.enabledExtensionCount = CANTIDAD(EXTENSIONES),
		.ppEnabledExtensionNames = EXTENSIONES,
	};
	OK(vkCreateDevice(d->fisico, &info, NULL, &d->logico));
	vkGetDeviceQueue(d->logico, 0, 0, &d->cola);
#define F(nombre) d->nombre = (PFN_vk##nombre)vkGetDeviceProcAddr(d->logico, "vk" #nombre);
	FUNCIONES(F)
#undef F
}

static void crear_bufer(struct dispositivo *d)
{
	const VkBufferCreateInfo info = {
		VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO,
		.size = BYTES_BUFER,
		.usage = VK_BUFFER_USAGE_INDEX_BUFFER_BIT | VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT |
			 VK_BUFFER_USAGE_TRANSFER_DST_BIT | VK_BUFFER_USAGE_STORAGE_BUFFER_BIT |
			 VK_BUFFER_USAGE_TRANSFORM_FEEDBACK_BUFFER_BIT_EXT | VK_BUFFER_USAGE_SHADER_DEVICE_ADDRESS_BIT |
			 VK_BUFFER_USAGE_CONDITIONAL_RENDERING_BIT_EXT,
	};
	OK(vkCreateBuffer(d->logico, &info, NULL, &d->bufer));

	VkMemoryRequirements requisitos;
	vkGetBufferMemoryRequirements(d->logico, d->bufer, &requisitos);
	const VkMemoryAllocateFlagsInfo banderas = {VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_FLAGS_INFO,
						    .flags = VK_MEMORY_ALLOCATE_DEVICE_ADDRESS_BIT};
	const VkMemoryAllocateInfo reserva = {
		VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, &banderas, requisitos.size,
		tipo_de_memoria(d, requisitos.memoryTypeBits,
				VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT)};
	OK(vkAllocateMemory(d->logico, &reserva, NULL, &d->memoria_bufer));
	OK(vkBindBufferMemory(d->logico, d->bufer, d->memoria_bufer, 0));
	OK(vkMapMemory(d->logico, d->memoria_bufer, 0, VK_WHOLE_SIZE, 0, (void **)&d->mapa));

	const VkBufferDeviceAddressInfo direccion = {VK_STRUCTURE_TYPE_BUFFER_DEVICE_ADDRESS_INFO, .buffer = d->bufer};
	d->direccion = vkGetBufferDeviceAddress(d->logico, &direccion);
}

static void crear_imagen(struct dispositivo *d)
{
	const VkImageCreateInfo info = {
		VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO,
		.imageType = VK_IMAGE_TYPE_2D,
		.format = VK_FORMAT_R8G8B8A8_UNORM,
		.extent = {LADO, LADO, 1},
		.mipLevels = 1,
		.arrayLayers = CAPAS,
		.samples = VK_SAMPLE_COUNT_1_BIT,
		.usage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT,
	};
	OK(vkCreateImage(d->logico, &info, NULL, &d->imagen));

	VkMemoryRequirements requisitos;
	vkGetImageMemoryRequirements(d->logico, d->imagen, &requisitos);
	const VkMemoryAllocateInfo reserva = {
		VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, NULL, requisitos.size,
		tipo_de_memoria(d, requisitos.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT)};
	OK(vkAllocateMemory(d->logico, &reserva, NULL, &d->memoria_imagen));
	OK(vkBindImageMemory(d->logico, d->imagen, d->memoria_imagen, 0));

	const VkImageViewCreateInfo vista = {
		VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO,
		.image = d->imagen,
		.viewType = VK_IMAGE_VIEW_TYPE_2D_ARRAY,
		.format = info.format,
		.subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, CAPAS},
	};
	OK(vkCreateImageView(d->logico, &vista, NULL, &d->vista));
}

static struct dispositivo abrir(VkInstance instancia, const char *texto)
{
	VkPhysicalDevice fisicos[16];
	uint32_t cantidad = CANTIDAD(fisicos);
	struct dispositivo d = {0};

	const VkResult resultado = vkEnumeratePhysicalDevices(instancia, &cantidad, fisicos);
	if (resultado != VK_INCOMPLETE)
		OK(resultado);
	for (uint32_t i = 0; i < cantidad && !d.fisico; i++) {
		vkGetPhysicalDeviceProperties(fisicos[i], &d.propiedades);
		if (strstr(d.propiedades.deviceName, texto))
			d.fisico = fisicos[i];
	}
	if (!d.fisico) {
		fprintf(stderr, "ERROR: ningún dispositivo de Vulkan contiene «%s»\n", texto);
		exit(2);
	}

	crear_logico(&d);
	crear_bufer(&d);
	crear_imagen(&d);

	const VkCommandPoolCreateInfo ordenes = {VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO};
	OK(vkCreateCommandPool(d.logico, &ordenes, NULL, &d.ordenes));
	const VkPushConstantRange constantes = {VK_SHADER_STAGE_ALL_GRAPHICS, 0, sizeof(VkDeviceAddress)};
	const VkPipelineLayoutCreateInfo disposicion = {VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO,
							.pushConstantRangeCount = 1, .pPushConstantRanges = &constantes};
	OK(vkCreatePipelineLayout(d.logico, &disposicion, NULL, &d.disposicion));
	return d;
}

static VkShaderModule crear_modulo(const struct dispositivo *d, const char *nombre)
{
	for (size_t i = 0; i < CANTIDAD(SOMBREADORES); i++) {
		if (strcmp(SOMBREADORES[i].nombre, nombre))
			continue;
		const VkShaderModuleCreateInfo info = {VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO,
						       .codeSize = SOMBREADORES[i].bytes,
						       .pCode = SOMBREADORES[i].codigo};
		VkShaderModule modulo;
		OK(vkCreateShaderModule(d->logico, &info, NULL, &modulo));
		return modulo;
	}
	fprintf(stderr, "ERROR: no existe el sombreador %s\n", nombre);
	exit(2);
}

/* Con vistas, cada una es un cuadro de la grilla de 4 x 4 con un recorte más chico. */
static uint32_t armar_vistas(const struct caso *c, VkViewport *vistas, VkRect2D *recortes)
{
	const bool varias = !strcmp(c->fs, "fs_vista");
	if (!varias) {
		vistas[0] = (VkViewport){0, 0, LADO, LADO, 0, 1};
		if (c->invertida)
			vistas[0] = (VkViewport){0, LADO, LADO, -LADO, 0, 1};
		recortes[0] = (VkRect2D){{0, 0}, {LADO, LADO}};
		return 1;
	}
	const int cuadro = LADO / 4;
	for (int i = 0; i < VISTAS; i++) {
		const int x = i % 4 * cuadro, y = i / 4 * cuadro;
		vistas[i] = (VkViewport){x - cuadro / 2, y - cuadro / 2, 2 * cuadro, 2 * cuadro, 0,
					 c->sesgo ? 1.0f : 1.0f - i / 32.0f};
		recortes[i] = (VkRect2D){{x + 1, y + 2}, {cuadro - 3, cuadro - 5}};
	}
	return VISTAS;
}

static VkPipeline crear_tuberia(const struct dispositivo *d, const struct caso *c)
{
	const char *const nombres[] = {c->vs, c->tcs, c->tes, c->gs, c->fs};
	static const VkShaderStageFlagBits ETAPAS[] = {
		VK_SHADER_STAGE_VERTEX_BIT, VK_SHADER_STAGE_TESSELLATION_CONTROL_BIT,
		VK_SHADER_STAGE_TESSELLATION_EVALUATION_BIT, VK_SHADER_STAGE_GEOMETRY_BIT, VK_SHADER_STAGE_FRAGMENT_BIT};
	VkPipelineShaderStageCreateInfo etapas[CANTIDAD(nombres)];
	uint32_t cantidad = 0;
	for (size_t i = 0; i < CANTIDAD(nombres); i++) {
		if (nombres[i])
			etapas[cantidad++] = (VkPipelineShaderStageCreateInfo){
				VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, .stage = ETAPAS[i],
				.module = crear_modulo(d, nombres[i]), .pName = "main"};
	}

	const VkPipelineVertexInputStateCreateInfo entrada = {VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO};
	const VkPipelineInputAssemblyStateCreateInfo armado = {
		VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO,
		.topology = c->tcs      ? VK_PRIMITIVE_TOPOLOGY_PATCH_LIST
			    : c->puntos ? VK_PRIMITIVE_TOPOLOGY_POINT_LIST
			    : c->tira   ? VK_PRIMITIVE_TOPOLOGY_TRIANGLE_STRIP
					: VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST,
		.primitiveRestartEnable = c->tira};
	const VkPipelineTessellationStateCreateInfo teselado = {
		VK_STRUCTURE_TYPE_PIPELINE_TESSELLATION_STATE_CREATE_INFO, .patchControlPoints = 3};

	VkViewport vistas[VISTAS];
	VkRect2D recortes[VISTAS];
	const uint32_t cantidad_vistas = armar_vistas(c, vistas, recortes);
	const VkPipelineViewportStateCreateInfo vista = {VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO, NULL, 0,
							 cantidad_vistas, vistas, cantidad_vistas, recortes};
	const VkPipelineRasterizationStateCreateInfo rasterizado = {
		VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO, .polygonMode = c->poligono,
		.cullMode = c->descarte, .frontFace = VK_FRONT_FACE_COUNTER_CLOCKWISE, .lineWidth = 1.0f,
		.depthBiasEnable = c->sesgo, .depthBiasConstantFactor = 4096.0f};
	const VkPipelineMultisampleStateCreateInfo muestras = {
		VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO, .rasterizationSamples = VK_SAMPLE_COUNT_1_BIT,
		.alphaToOneEnable = c->alfa_a_uno};
	/* Con la mezcla activa, la opacidad que sale del sombreador cambia el color. */
	const VkPipelineColorBlendAttachmentState destino = {
		.blendEnable = c->alfa_a_uno,
		.srcColorBlendFactor = VK_BLEND_FACTOR_SRC_ALPHA,
		.dstColorBlendFactor = VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA,
		.srcAlphaBlendFactor = VK_BLEND_FACTOR_ONE,
		.dstAlphaBlendFactor = VK_BLEND_FACTOR_ZERO,
		.colorWriteMask = 0xf};
	const VkPipelineColorBlendStateCreateInfo mezcla = {VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO,
							    .attachmentCount = 1, .pAttachments = &destino};
	const VkFormat formato = VK_FORMAT_R8G8B8A8_UNORM;
	const VkPipelineRenderingCreateInfo dibujo = {VK_STRUCTURE_TYPE_PIPELINE_RENDERING_CREATE_INFO,
						      .viewMask = c->multivista ? (1u << CAPAS) - 1 : 0,
						      .colorAttachmentCount = 1, .pColorAttachmentFormats = &formato};
	const VkGraphicsPipelineCreateInfo entera = {
		VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO,
		&dibujo,
		.stageCount = cantidad,
		.pStages = etapas,
		.pVertexInputState = &entrada,
		.pInputAssemblyState = &armado,
		.pTessellationState = c->tcs ? &teselado : NULL,
		.pViewportState = &vista,
		.pRasterizationState = &rasterizado,
		.pMultisampleState = &muestras,
		.pColorBlendState = &mezcla,
		.layout = d->disposicion,
	};

	VkPipeline tuberia;
	if (!c->sin_enlazar) {
		OK(vkCreateGraphicsPipelines(d->logico, VK_NULL_HANDLE, 1, &entera, NULL, &tuberia));
	} else {
		/* Cada parte se compila sin saber cuál es la otra. */
		static const VkGraphicsPipelineLibraryFlagsEXT PARTES[] = {
			VK_GRAPHICS_PIPELINE_LIBRARY_VERTEX_INPUT_INTERFACE_BIT_EXT,
			VK_GRAPHICS_PIPELINE_LIBRARY_PRE_RASTERIZATION_SHADERS_BIT_EXT,
			VK_GRAPHICS_PIPELINE_LIBRARY_FRAGMENT_SHADER_BIT_EXT,
			VK_GRAPHICS_PIPELINE_LIBRARY_FRAGMENT_OUTPUT_INTERFACE_BIT_EXT};
		VkPipeline partes[CANTIDAD(PARTES)];
		for (size_t i = 0; i < CANTIDAD(PARTES); i++) {
			const VkGraphicsPipelineLibraryCreateInfoEXT parte = {
				VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_LIBRARY_CREATE_INFO_EXT, &dibujo, PARTES[i]};
			VkGraphicsPipelineCreateInfo info = entera;
			info.pNext = &parte;
			info.flags = VK_PIPELINE_CREATE_LIBRARY_BIT_KHR;
			info.stageCount = i == 1 ? cantidad - 1 : i == 2 ? 1 : 0;
			info.pStages = i == 2 ? &etapas[cantidad - 1] : etapas;
			OK(vkCreateGraphicsPipelines(d->logico, VK_NULL_HANDLE, 1, &info, NULL, &partes[i]));
		}
		const VkPipelineLibraryCreateInfoKHR lista = {VK_STRUCTURE_TYPE_PIPELINE_LIBRARY_CREATE_INFO_KHR,
							      .libraryCount = CANTIDAD(partes), .pLibraries = partes};
		const VkGraphicsPipelineCreateInfo info = {VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO, &lista,
							   .layout = d->disposicion};
		OK(vkCreateGraphicsPipelines(d->logico, VK_NULL_HANDLE, 1, &info, NULL, &tuberia));
		for (size_t i = 0; i < CANTIDAD(partes); i++)
			vkDestroyPipeline(d->logico, partes[i], NULL);
	}
	for (uint32_t i = 0; i < cantidad; i++)
		vkDestroyShaderModule(d->logico, etapas[i].module, NULL);
	return tuberia;
}

static void preparar_datos(const struct dispositivo *d, const struct caso *c)
{
	const uint32_t instancias = c->instancias ? c->instancias : 1;
	memset(d->mapa, 0, BYTES_BUFER);

	uint16_t *indices = (uint16_t *)(d->mapa + EN_INDICES);
	for (int i = 0; i < VERTICES; i++)
		indices[i] = c->tira && i % 7 == 6 ? REINICIO : VERTICES - 1 - i;

	if (c->dibujo == INDEXADO_INDIRECTO) {
		VkDrawIndexedIndirectCommand *dibujos = (void *)(d->mapa + EN_DIBUJOS);
		dibujos[0] = (VkDrawIndexedIndirectCommand){18, instancias, 0, 0, 0};
		dibujos[1] = (VkDrawIndexedIndirectCommand){12, instancias, 24, 6, 1};
	} else {
		VkDrawIndirectCommand *dibujos = (void *)(d->mapa + EN_DIBUJOS);
		dibujos[0] = (VkDrawIndirectCommand){18, instancias, 0, 0};
		dibujos[1] = (VkDrawIndirectCommand){0, instancias, 0, 0};
		dibujos[2] = (VkDrawIndirectCommand){12, instancias, 24, 1};
		/* Sólo lo dibuja quien ignora el conteo */
		dibujos[3] = (VkDrawIndirectCommand){VERTICES, instancias, 0, 0};
	}
	*(uint32_t *)(d->mapa + EN_CONTEO) = 3;
	*(uint32_t *)(d->mapa + EN_CONDICION) = c->condicion ? c->condicion - 1 : 0;
}

static void grabar_dibujo(const struct dispositivo *d, const struct caso *c, VkCommandBuffer o)
{
	const uint32_t instancias = c->instancias ? c->instancias : 1;
	switch (c->dibujo) {
	case DIRECTO:
		/* Dos dibujos: el segundo arranca en otro vértice y otra instancia. */
		vkCmdDraw(o, VERTICES - 12, instancias, 0, 0);
		vkCmdDraw(o, 12, instancias, VERTICES - 12, 1);
		break;
	case INDEXADO:
		vkCmdDrawIndexed(o, VERTICES, instancias, 0, 0, 0);
		break;
	case INDIRECTO:
		vkCmdDrawIndirect(o, d->bufer, EN_DIBUJOS, 3, sizeof(VkDrawIndirectCommand));
		break;
	case CON_CONTEO:
		vkCmdDrawIndirectCount(o, d->bufer, EN_DIBUJOS, d->bufer, EN_CONTEO, 4, sizeof(VkDrawIndirectCommand));
		break;
	case INDEXADO_INDIRECTO:
		vkCmdDrawIndexedIndirect(o, d->bufer, EN_DIBUJOS, 2, sizeof(VkDrawIndexedIndirectCommand));
		break;
	}
}

static void barrera_imagen(const struct dispositivo *d, VkCommandBuffer o, VkImageLayout antes, VkImageLayout despues)
{
	const VkImageMemoryBarrier barrera = {
		VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER,
		.srcAccessMask = VK_ACCESS_MEMORY_WRITE_BIT,
		.dstAccessMask = VK_ACCESS_MEMORY_READ_BIT | VK_ACCESS_MEMORY_WRITE_BIT,
		.oldLayout = antes,
		.newLayout = despues,
		.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
		.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED,
		.image = d->imagen,
		.subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, CAPAS},
	};
	vkCmdPipelineBarrier(o, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, 0, 0, NULL, 0, NULL,
			     1, &barrera);
}

static void grabar(const struct dispositivo *d, const struct caso *c, VkPipeline tuberia, VkCommandBuffer o)
{
	const VkCommandBufferBeginInfo inicio = {VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO,
						 .flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT};
	OK(vkBeginCommandBuffer(o, &inicio));
	barrera_imagen(d, o, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL);

	const VkRenderingAttachmentInfo color = {
		VK_STRUCTURE_TYPE_RENDERING_ATTACHMENT_INFO,
		.imageView = d->vista,
		.imageLayout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL,
		.loadOp = VK_ATTACHMENT_LOAD_OP_CLEAR,
		.storeOp = VK_ATTACHMENT_STORE_OP_STORE,
		.clearValue.color.float32 = {0, 0, 0, 0},
	};
	const VkRenderingInfo dibujo = {VK_STRUCTURE_TYPE_RENDERING_INFO, .renderArea = {{0, 0}, {LADO, LADO}},
					.layerCount = CAPAS, .viewMask = c->multivista ? (1u << CAPAS) - 1 : 0,
					.colorAttachmentCount = 1, .pColorAttachments = &color};
	const VkConditionalRenderingBeginInfoEXT condicion = {VK_STRUCTURE_TYPE_CONDITIONAL_RENDERING_BEGIN_INFO_EXT,
							      .buffer = d->bufer, .offset = EN_CONDICION};
	const VkDeviceSize lugar = EN_CAPTURA, bytes = BYTES_CAPTURA;

	vkCmdBeginRendering(o, &dibujo);
	vkCmdBindPipeline(o, VK_PIPELINE_BIND_POINT_GRAPHICS, tuberia);
	vkCmdPushConstants(o, d->disposicion, VK_SHADER_STAGE_ALL_GRAPHICS, 0, sizeof(d->direccion), &d->direccion);
	vkCmdBindIndexBuffer(o, d->bufer, EN_INDICES, VK_INDEX_TYPE_UINT16);
	if (c->captura) {
		d->CmdBindTransformFeedbackBuffersEXT(o, 0, 1, &d->bufer, &lugar, &bytes);
		d->CmdBeginTransformFeedbackEXT(o, 0, 0, NULL, NULL);
	}
	if (c->condicion)
		d->CmdBeginConditionalRenderingEXT(o, &condicion);
	grabar_dibujo(d, c, o);
	if (c->condicion)
		d->CmdEndConditionalRenderingEXT(o);
	if (c->captura)
		d->CmdEndTransformFeedbackEXT(o, 0, 0, NULL, NULL);
	vkCmdEndRendering(o);

	barrera_imagen(d, o, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL);
	const VkBufferImageCopy copia = {.bufferOffset = EN_IMAGEN, .imageSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, CAPAS},
					 .imageExtent = {LADO, LADO, 1}};
	vkCmdCopyImageToBuffer(o, d->imagen, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL, d->bufer, 1, &copia);
	const VkMemoryBarrier para_leer = {VK_STRUCTURE_TYPE_MEMORY_BARRIER, .srcAccessMask = VK_ACCESS_MEMORY_WRITE_BIT,
					   .dstAccessMask = VK_ACCESS_HOST_READ_BIT};
	vkCmdPipelineBarrier(o, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, VK_PIPELINE_STAGE_HOST_BIT, 0, 1, &para_leer, 0, NULL, 0,
			     NULL);
	OK(vkEndCommandBuffer(o));
}

static void correr(const struct dispositivo *d, const struct caso *c, struct resultado *r)
{
	const VkPipeline tuberia = crear_tuberia(d, c);
	const VkCommandBufferAllocateInfo reserva = {VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO,
						     .commandPool = d->ordenes, .commandBufferCount = 1};
	VkCommandBuffer ordenes;
	OK(vkAllocateCommandBuffers(d->logico, &reserva, &ordenes));
	preparar_datos(d, c);
	grabar(d, c, tuberia, ordenes);

	const VkFenceCreateInfo info = {VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
	VkFence aviso;
	OK(vkCreateFence(d->logico, &info, NULL, &aviso));
	const VkSubmitInfo envio = {VK_STRUCTURE_TYPE_SUBMIT_INFO, .commandBufferCount = 1, .pCommandBuffers = &ordenes};
	OK(vkQueueSubmit(d->cola, 1, &envio, aviso));
	OK(vkWaitForFences(d->logico, 1, &aviso, VK_TRUE, ESPERA_NS));

	memcpy(r->imagen, d->mapa + EN_IMAGEN, sizeof(r->imagen));
	memcpy(r->datos, d->mapa + EN_ESCRITURAS, sizeof(r->datos));
	vkDestroyFence(d->logico, aviso, NULL);
	vkFreeCommandBuffers(d->logico, d->ordenes, 1, &ordenes);
	vkDestroyPipeline(d->logico, tuberia, NULL);
}

static void correr_referencia(const struct dispositivo *d, const struct caso *c, struct resultado *r)
{
	if (!c->vs_capas[0]) {
		correr(d, c, r);
		return;
	}
	static struct resultado capa;
	const size_t bytes = BYTES_IMAGEN / CAPAS;
	for (int i = 0; i < CAPAS; i++) {
		struct caso una = *c;
		una.vs = c->vs_capas[i];
		una.multivista = false;
		correr(d, &una, &capa);
		memcpy(r->imagen + i * bytes, capa.imagen, bytes);
	}
	memcpy(r->datos, capa.datos, sizeof(r->datos));
}

/* El borde de una primitiva puede caer en el píxel de al lado: cada píxel tiene que tener uno
 * parecido en la otra imagen, a un píxel de distancia como mucho.
 */
static int sin_pareja(const uint8_t *a, const uint8_t *b)
{
	int cuenta = 0;
	for (int y = 0; y < FILAS; y++) {
		for (int x = 0; x < LADO; x++) {
			const uint8_t *pixel = a + (y * LADO + x) * 4;
			bool hay = false;
			for (int v = 0; v < 9 && !hay; v++) {
				const int vx = x + v % 3 - 1, vy = y + v / 3 - 1;
				if (vx < 0 || vy < 0 || vx >= LADO || vy >= FILAS)
					continue;
				const uint8_t *otro = b + (vy * LADO + vx) * 4;
				int distancia = 0;
				for (int i = 0; i < 4; i++)
					distancia = fmax(distancia, abs(pixel[i] - otro[i]));
				hay = distancia <= TOLERANCIA;
			}
			cuenta += !hay;
		}
	}
	return cuenta;
}

/* Lo que escribieron los sombreadores son enteros; lo que se capturó, posiciones. Dónde empiezan
 * las diferencias dice más que saber que las hay.
 */
static bool mismos_datos(const struct resultado *a, const struct resultado *b)
{
	const float ERROR_ADMITIDO = 1e-3f;
	const int MOSTRADAS = 8;
	int distintas = 0;
	for (size_t i = 0; i < sizeof(a->datos); i += sizeof(uint32_t)) {
		uint32_t x, y;
		float real_x, real_y;
		memcpy(&x, a->datos + i, sizeof(x));
		memcpy(&y, b->datos + i, sizeof(y));
		memcpy(&real_x, &x, sizeof(real_x));
		memcpy(&real_y, &y, sizeof(real_y));
		if (x == y || (i >= EN_CAPTURA && fabsf(real_x - real_y) <= ERROR_ADMITIDO))
			continue;
		if (distintas++ < MOSTRADAS)
			printf("\n    byte %zu: %#x (%g) y %#x (%g)", i, x, real_x, y, real_y);
	}
	if (distintas)
		printf("\n    %d palabras distintas\n%-30s ", distintas, "");
	return distintas == 0;
}

static int dibujados(const uint8_t *imagen)
{
	int cuenta = 0;
	for (int i = 0; i < LADO * FILAS; i++)
		cuenta += imagen[i * 4 + 3] != 0;
	return cuenta;
}

static void guardar(const char *caso, const char *quien, const uint8_t *imagen)
{
	char nombre[256];
	snprintf(nombre, sizeof(nombre), "%s-%s.ppm", caso, quien);
	FILE *archivo = fopen(nombre, "wb");
	if (!archivo) {
		perror(nombre);
		return;
	}
	fprintf(archivo, "P6 %d %d 255\n", LADO, FILAS);
	for (int i = 0; i < LADO * FILAS; i++)
		fwrite(imagen + i * 4, 1, 3, archivo);
	fclose(archivo);
}

static bool elegido(const struct caso *c, char **nombres, int cantidad)
{
	for (int i = 0; i < cantidad; i++) {
		if (!strcmp(nombres[i], c->nombre))
			return true;
	}
	return cantidad == 0;
}

int main(int argc, char **argv)
{
	/* La diferencia de borde que se admite, en píxeles de los 16384 de cada capa */
	const int PERMITIDOS = 24;
	/* Vulkan deja elegir por qué píxeles pasa una línea, y ahí también cambia el color: se admite uno
	 * de cada tantos de los dibujados.
	 */
	const int LINEA_UNO_CADA = 100;
	const char *texto = "Mali";
	int primero = 1;

	setvbuf(stdout, NULL, _IOLBF, 0);
	if (primero < argc && !strcmp(argv[primero], "-l")) {
		for (size_t i = 0; i < CANTIDAD(CASOS); i++)
			puts(CASOS[i].nombre);
		return 0;
	}
	if (primero + 1 < argc && !strcmp(argv[primero], "-d")) {
		texto = argv[primero + 1];
		primero += 2;
	}

	const VkApplicationInfo app = {VK_STRUCTURE_TYPE_APPLICATION_INFO, .apiVersion = VK_API_VERSION_1_3};
	const VkInstanceCreateInfo info = {VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, .pApplicationInfo = &app};
	VkInstance instancia;
	OK(vkCreateInstance(&info, NULL, &instancia));
	const struct dispositivo probado = abrir(instancia, texto);
	const struct dispositivo referencia = abrir(instancia, "llvmpipe");
	const bool contra_si_mismo = strstr(probado.propiedades.deviceName, "llvmpipe");
	printf("probado:    %s\nreferencia: %s\n", probado.propiedades.deviceName, referencia.propiedades.deviceName);

	static struct resultado a, b;
	int fallas = 0, corridos = 0;
	for (size_t i = 0; i < CANTIDAD(CASOS); i++) {
		const struct caso *c = &CASOS[i];
		if (!elegido(c, argv + primero, argc - primero))
			continue;
		/* Si la GPU se cuelga, el último nombre en pantalla dice con qué. */
		printf("%-30s ", c->nombre);
		fflush(stdout);
		if (contra_si_mismo && c->vs_capas[0]) {
			puts("SALTADO: llvmpipe tiene un defecto conocido en este caso");
			continue;
		}
		correr_referencia(&referencia, c, &b);
		correr(&probado, c, &a);

		const int distintos = fmax(sin_pareja(a.imagen, b.imagen), sin_pareja(b.imagen, a.imagen));
		const int permitidos = c->poligono == VK_POLYGON_MODE_LINE
					       ? fmax(PERMITIDOS, dibujados(b.imagen) / LINEA_UNO_CADA)
					       : PERMITIDOS;
		const bool datos = !c->compara_datos || mismos_datos(&a, &b);
		const bool vacio = c->condicion != 1 && dibujados(b.imagen) == 0;
		const bool bien = distintos <= permitidos && datos && !vacio;
		printf("%s  %5d y %5d píxeles, %d distintos%s%s\n", bien ? "BIEN" : "MAL ", dibujados(a.imagen),
		       dibujados(b.imagen), distintos, datos ? "" : ", memoria distinta",
		       vacio ? ", la referencia no dibujó nada" : "");
		if (!bien) {
			guardar(c->nombre, "probado", a.imagen);
			guardar(c->nombre, "referencia", b.imagen);
		}
		corridos++;
		fallas += !bien;
	}
	printf("%d casos, %d con diferencias\n", corridos, fallas);
	if (corridos == 0) {
		fprintf(stderr, "ERROR: ningún caso con ese nombre\n");
		return 2;
	}
	return fallas != 0;
}

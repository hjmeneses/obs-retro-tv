// K2I Voice Box - Shader procedural para OBS Studio (obs-shaderfilter)
// Compatible con Audio Move (move-transition) o simulación de voz integrada.

uniform bool modo_demo<
    string label = "Simular voz (Modo Demo)";
> = true;

uniform float nivel_audio<
    string label = "Nivel de audio (vincular a Audio Move)";
    string widget_type = "slider";
    float minimum = 0.0;
    float maximum = 1.0;
    float step = 0.01;
> = 0.65;

uniform float velocidad_demo<
    string label = "Velocidad de simulación";
    string widget_type = "slider";
    float minimum = 0.2;
    float maximum = 3.0;
    float step = 0.05;
> = 1.0;

uniform bool mostrar_botones<
    string label = "Mostrar indicadores (NORMAL/AUTO/PURSUIT)";
> = true;

uniform int modo_operacion<
    string label = "Modo activo (0=Ninguno, 1=Normal, 2=Auto, 3=Pursuit)";
    string widget_type = "slider";
    int minimum = 0;
    int maximum = 3;
    int step = 1;
> = 2;

uniform float4 color_led<
    string label = "Color de LEDs (Rojo=KITT, Ámbar=KARR)";
> = { 1.0, 0.07, 0.03, 1.0 };

uniform float escala<
    string label = "Escala";
    string widget_type = "slider";
    float minimum = 0.4;
    float maximum = 2.0;
    float step = 0.05;
> = 1.0;

uniform float intensidad_brillo<
    string label = "Brillo / Bloom";
    string widget_type = "slider";
    float minimum = 0.0;
    float maximum = 2.5;
    float step = 0.05;
> = 1.15;

uniform float intensidad_scanlines<
    string label = "Intensidad de Scanlines";
    string widget_type = "slider";
    float minimum = 0.0;
    float maximum = 1.0;
    float step = 0.05;
> = 0.35;

uniform float curvatura_crt<
    string label = "Curvatura CRT";
    string widget_type = "slider";
    float minimum = 0.0;
    float maximum = 0.5;
    float step = 0.02;
> = 0.14;

uniform float opacidad_fondo<
    string label = "Opacidad del panel oscuro";
    string widget_type = "slider";
    float minimum = 0.0;
    float maximum = 1.0;
    float step = 0.05;
> = 1.0;

// --- Funciones auxiliares ---

float sdRoundBox(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float simularVoz(float t) {
    // Cadencia silábica con pausas naturales tipo modulador de voz
    float frase = sin(t * 1.35) * 0.5 + 0.5;
    float pausa = smoothstep(0.16, 0.40, sin(t * 0.72 + sin(t * 0.29) * 1.4) * 0.5 + 0.5);
    float s1 = sin(t * 11.4) * 0.5 + 0.5;
    float s2 = sin(t * 17.9 + 1.3) * 0.5 + 0.5;
    float s3 = sin(t * 6.2 + 2.6) * 0.5 + 0.5;
    float silabas = s1 * 0.45 + s2 * 0.30 + s3 * 0.25;
    float nivel = pausa * (0.25 + 0.75 * frase) * (0.35 + 0.65 * silabas);
    return clamp(0.12 + nivel * 0.88, 0.0, 1.0);
}

// Color de cada indicador (sin arreglos locales: OpenGL no los convierte bien)
float3 colorBoton(int b) {
    if (b == 0)
        return float3(0.08, 0.95, 0.32); // NORMAL (Verde)
    if (b == 1)
        return float3(1.00, 0.65, 0.05); // AUTO (Ámbar)
    return float3(1.00, 0.10, 0.08);     // PURSUIT (Rojo)
}

float4 mainImage(VertData v_in) : TARGET {
    float4 fuente = image.Sample(textureSampler, v_in.uv);

    // 1. Curvatura CRT opcional
    float2 uv = v_in.uv;
    if (curvatura_crt > 0.001) {
        float2 cc = uv - 0.5;
        float dist2 = dot(cc, cc);
        uv = uv + cc * dist2 * curvatura_crt;
    }

    // Recorte del bisel si la curvatura sale de [0, 1]
    float en_pantalla = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);

    // 2. Coordenadas centradas con corrección de aspecto
    float aspect = uv_size.x / max(uv_size.y, 1.0);
    float2 p = (uv - 0.5) * float2(aspect, 1.0) / max(escala, 0.1);

    // 3. Nivel de amplitud actual
    float t = elapsed_time * velocidad_demo;
    float amp_base = modo_demo ? simularVoz(t) : saturate(nivel_audio);

    // Desplazar la caja de voz ligeramente hacia arriba si hay botones
    float y_offset = mostrar_botones ? -0.065 : 0.0;
    float2 pv = float2(p.x, p.y - y_offset);

    // 4. Fondo tipo acrílico ahumado con viñeta
    float vig = 1.0 - dot((uv - 0.5) * 1.25, (uv - 0.5) * 1.25);
    float3 fondo_panel = float3(0.015, 0.012, 0.014) * clamp(vig, 0.25, 1.0);

    // 5. Renderizado de las 3 columnas de LEDs
    float3 leds_color = float3(0.0, 0.0, 0.0);
    float3 leds_glow = float3(0.0, 0.0, 0.0);

    float col_spacing = 0.195;
    float step_y = 0.041;
    float2 led_half_size = float2(0.072, step_y * 0.34);
    float led_radius = 0.007;

    // Color del núcleo sobreexpuesto (blanco-rosado cálido para rojo, crema para ámbar)
    float3 hot_core = lerp(color_led.rgb, float3(1.0, 0.92, 0.85), 0.72);

    // LED apagado (rojo muy oscuro visible bajo el cristal)
    float3 superficie_apagada = color_led.rgb * 0.075 + float3(0.01, 0.005, 0.005);

    for (int c = -1; c <= 1; c++) {
        float col_x = float(c) * col_spacing;
        float max_idx = (c == 0) ? 8.0 : 6.0; // 16 LEDs centro, 12 laterales

        // Las columnas laterales siguen a la central con menor altura y ligera variación
        float col_amp = amp_base;
        if (c != 0) {
            float var_lat = modo_demo ? (0.92 + 0.08 * sin(t * 9.5 + float(c) * 1.7)) : 1.0;
            col_amp = saturate(amp_base * 0.74 * var_lat);
        }

        // Halo amplio: sale de la barra completa de LEDs encendidos (no de cada
        // LED), así no se corta en franjas a los lados de la columna
        float encendidos = 0.0;
        for (int i = 0; i < 8; i++) {
            if (float(i) < max_idx) {
                float pos_i = (float(i) + 0.5) / max_idx;
                encendidos += smoothstep(pos_i - 0.06, pos_i + 0.04, col_amp);
            }
        }
        float alto_barra = max(encendidos - 0.5, 0.0) * step_y + led_half_size.y;
        float d_barra = sdRoundBox(float2(pv.x - col_x, pv.y), float2(led_half_size.x, alto_barra), led_radius);
        leds_glow += color_led.rgb * exp(-max(d_barra, 0.0) * 9.5) * 0.22 * saturate(encendidos) * intensidad_brillo;

        // Fila más cercana, contando hacia abajo y hacia arriba desde el centro
        // (fila j en y = (j + 0.5) * step_y, con j de -max_idx a max_idx - 1).
        // Se suman también tres filas hacia cada lado: así el halo cercano de
        // un LED no se corta a la mitad del espacio con su vecino.
        float j0 = floor(pv.y / step_y);

        for (int k = -3; k <= 3; k++) {
            float j = j0 + float(k);
            if (j < -max_idx || j > max_idx - 1.0)
                continue;

            // Índice desde el centro (0 = el más cercano al centro)
            float idx = (j >= 0.0) ? j : (-j - 1.0);
            float led_center_y = (j + 0.5) * step_y;

            float2 local_p = float2(pv.x - col_x, pv.y - led_center_y);
            float d = sdRoundBox(local_p, led_half_size, led_radius);

            // Umbral de encendido suave para este segmento
            float led_pos = (idx + 0.5) / max_idx;
            float lit = smoothstep(led_pos - 0.06, led_pos + 0.04, col_amp);

            // Máscara nítida del cuerpo del LED
            float mask = 1.0 - smoothstep(-0.002, 0.003, d);

            // Gradiente interno del LED (más brillante en el centro de cada pastilla)
            float2 rel = local_p / led_half_size;
            float centro_led = exp(-dot(rel, rel) * 1.35);
            float3 superficie_encendida = lerp(color_led.rgb * 1.15, hot_core * 1.35, centro_led);

            leds_color += mask * lerp(superficie_apagada, superficie_encendida, lit);

            // Halo cercano / Bloom analógico que sangra hacia afuera
            float glow_cercano = exp(-max(d, 0.0) * 28.0) * 0.55;
            leds_glow += color_led.rgb * glow_cercano * lit * intensidad_brillo;
        }
    }

    // 6. Indicadores de modo (NORMAL / AUTO / PURSUIT)
    float3 botones_color = float3(0.0, 0.0, 0.0);
    if (mostrar_botones) {
        float btn_y = 0.365;
        float2 btn_size = float2(0.072, 0.042);

        for (int b = 0; b < 3; b++) {
            float bx = float(b - 1) * col_spacing;
            float2 bp = float2(p.x - bx, p.y - btn_y);
            float db = sdRoundBox(bp, btn_size, 0.008);

            float activo = (modo_operacion == (b + 1)) ? 1.0 : 0.0;
            float cuerpo = 1.0 - smoothstep(-0.002, 0.003, db);

            // Borde luminoso interior estilo interruptor retroiluminado de los 80
            float borde = smoothstep(-0.011, -0.005, db) * cuerpo;
            float brillo_btn = lerp(0.10, 1.0, activo);

            float3 col_b = colorBoton(b);
            float3 relleno = lerp(col_b * 0.45, lerp(col_b, float3(1.0, 0.96, 0.9), 0.35), borde);
            botones_color += cuerpo * relleno * brillo_btn;

            // Halo del botón activo
            float glow_b = exp(-max(db, 0.0) * 24.0) * 0.45 * activo * intensidad_brillo;
            botones_color += col_b * glow_b;
        }
    }

    // 7. Composición: panel y luces con scanlines; la fuente original pasa
    //    sin oscurecerse donde el panel es transparente
    float scan_mult = 1.0;
    if (intensidad_scanlines > 0.001) {
        float scan = sin(uv.y * uv_size.y * 3.14159) * 0.5 + 0.5;
        scan_mult = lerp(1.0, 0.55 + 0.45 * scan, intensidad_scanlines);
    }

    float3 luces = (leds_color + leds_glow + botones_color) * en_pantalla;
    float3 panel = fondo_panel * en_pantalla * scan_mult;

    float3 final_rgb = lerp(fuente.rgb, panel, opacidad_fondo) + luces * scan_mult;
    float final_a = max(fuente.a, saturate(opacidad_fondo * en_pantalla + length(luces)));
    return float4(final_rgb, final_a);
}

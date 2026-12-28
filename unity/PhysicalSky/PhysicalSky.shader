// Physical Sky for ValheimSkies (Hidden/ValheimSkies/PhysicalSky in the valheim_physical_sky bundle): a cheap
// atmosphere laid over the game's sky right after the skybox. Drawn on a box of directions around the camera, shaded only
// where the depth buffer shows sky; no look-up tables and no extra cameras. Our own code.
//
// The sky: the day colour overhead, paler toward the horizon; a soft glow around the sun; at sunrise and sunset the
// sunset colour along the horizon (strongest toward the sun) with the sky above darkening toward purple; at the horizon
// it meets the game's fog colour, so the land's fog joins it. At night (and in bad weather, and by the Strength setting)
// it gives way to the game's own sky: out = sky * cover + game * (1 - cover).
Shader "Hidden/ValheimSkies/PhysicalSky"
{
    SubShader
    {
        Tags { "Queue" = "Background" "RenderType" = "Background" "PreviewType" = "Skybox" }
        Pass
        {
            ZTest LEqual
            ZWrite Off
            Cull Off
            Blend One SrcAlpha

            CGPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag
            #pragma target 3.0
            #include "UnityCG.cginc"

            float4 _PSDay;      // day sky colour (linear)
            float4 _PSSunset;   // sunset colour (linear)
            float4 _PSSunDir;   // the sun's direction (also at night)
            float4 _PSCover;    // x: how much of our sky shows (weather x strength)

            // The sky's shape: a box of directions around the camera, four sides and a top. The sides end a little below
            // the horizon, where the sky has faded out (6 degrees below it) even at the corners
            static const float Below = -0.15;
            static const float2 Corners[6] = { float2(-1, 0), float2(-1, 1), float2(1, 0), float2(1, 0), float2(-1, 1), float2(1, 1) };

            struct Varyings
            {
                float4 position : SV_POSITION;
                float3 ray : TEXCOORD0;
                // The same all over the sky, so worked out here instead of at every pixel
                nointerpolation float4 sun : TEXCOORD1;         // xyz: the sun's direction, w: how much twilight
                nointerpolation float4 horizon : TEXCOORD2;     // rgb: the day colour at the horizon, w: brightness with the sun's height
                nointerpolation float4 dusk : TEXCOORD3;        // rgb: the sky overhead at twilight, w: how much of our sky shows
                nointerpolation float4 sunGlow : TEXCOORD4;     // rgb: the glow around the sun
                nointerpolation float2 sunFlat : TEXCOORD5;     // the sun's direction along the ground
            };

            float2 Flat(float3 v)
            {
                float l = dot(v.xz, v.xz);
                return l > 1e-8 ? v.xz * rsqrt(l) : float2(0.0, 0.0);
            }

            Varyings Vert(uint id : SV_VertexID)
            {
                Varyings o;
                uint face = id / 6;
                float2 corner = Corners[id % 6];
                float height = lerp(Below, 1.0, corner.y);
                float3 d = face == 0 ? float3(corner.x, height, 1.0)
                    : face == 1 ? float3(corner.x, height, -1.0)
                    : face == 2 ? float3(1.0, height, corner.x)
                    : face == 3 ? float3(-1.0, height, corner.x)
                    : float3(corner.x, 1.0, corner.y * 2.0 - 1.0);
                o.ray = d;
                o.position = mul(UNITY_MATRIX_VP, float4(d, 0.0));  // (w 0: a direction, so the camera's position does not matter)
                #if UNITY_REVERSED_Z
                o.position.z = 0.0;
                #else
                o.position.z = o.position.w;
                #endif

                float3 s = normalize(_PSSunDir.xyz);
                float sunH = s.y;

                // Daylight, and the twilight band (sun from about 12 degrees below to 14 above the horizon)
                float day = smoothstep(-0.12, 0.3, sunH);
                float tw = saturate(1.0 - abs(sunH - 0.03) / 0.24);
                tw = tw * tw * (3.0 - 2.0 * tw);

                float3 dayCol = _PSDay.rgb;
                float peak = max(dayCol.r, max(dayCol.g, dayCol.b));
                float3 sunTint = lerp(float3(1.0, 0.95, 0.85), _PSSunset.rgb * 1.5, tw);

                o.sun = float4(s, tw);
                o.horizon = float4(lerp(dayCol, peak.xxx * 1.05, 0.45), lerp(0.08, 1.0, day));
                o.dusk = float4(lerp(dayCol, _PSSunset.rgb, 0.35) * 0.4, _PSCover.x * smoothstep(-0.2, 0.02, sunH));
                o.sunGlow = float4(sunTint * (0.36 / 12.566 * 0.06) * saturate(day + tw) * step(-0.05, sunH), 0.0);
                o.sunFlat = Flat(s);
                return o;
            }

            float4 Frag(Varyings i) : SV_Target
            {
                float3 d = normalize(i.ray);
                float h = d.y;
                float hp = saturate(h);
                float tw = i.sun.w;

                // Overhead the day colour; toward the horizon paler and a little brighter
                float grad = 1.0 - hp;
                grad *= grad;
                grad *= grad;
                grad *= grad;   // (to the power of 8)
                float3 sky = lerp(_PSDay.rgb, i.horizon.rgb, grad);

                // Twilight: the upper sky darkens toward purple
                sky = lerp(sky, i.dusk.rgb, tw * (1.0 - grad));

                // The sunset colour along the horizon, strongest toward the sun
                float az = saturate(0.5 + 0.5 * dot(Flat(d), i.sunFlat));
                float glow = tw * exp(-hp * 5.0) * (0.25 + 0.75 * az * az);
                sky = lerp(sky, _PSSunset.rgb, saturate(glow));

                // Brightness with the sun's height
                sky *= i.horizon.w;

                // A soft glow around the sun (Henyey-Greenstein, g 0.8), warmer at twilight
                float g = max(1.64 - 1.6 * dot(d, i.sun.xyz), 1e-4);
                sky += i.sunGlow.rgb / (g * sqrt(g));

                // At the horizon our sky meets the game's fog
                float fogBlend = 1.0 - smoothstep(-0.02, 0.12, h);
                sky = lerp(sky, unity_FogColor.rgb, fogBlend * 0.8);

                // How much of it shows: fades out at night (the game's stars and sky come through) and below the horizon
                float cover = i.dusk.w * smoothstep(-0.1, 0.0, h);
                return float4(sky * cover, 1.0 - cover);
            }
            ENDCG
        }
    }
}

// Comet for ValheimSkies (Hidden/ValheimSkies/Comet in the valheim_physical_sky bundle): a glowing head with a broad, pale
// dust tail and a thin blue gas tail, drawn right after the skybox (so the game's clouds pass in front of it) on one quad
// placed on the sky by direction (MeteorsAndComets.cs). Our own code.
Shader "Hidden/ValheimSkies/Comet"
{
    SubShader
    {
        Tags { "Queue" = "Background" "RenderType" = "Background" "PreviewType" = "Skybox" }
        Pass
        {
            ZTest LEqual
            ZWrite Off
            Cull Off
            Blend One One

            CGPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag
            #pragma target 3.0
            #include "UnityCG.cginc"

            float4 _CometHead;      // xyz: the head's direction, w: the tail's length (tangent of its angle)
            float4 _CometTail;      // xyz: the way the tail points, at right angles to the head, w: how much the dust tail bends
            float4 _CometColour;    // rgb: brightness and how much shows, over the tint; w: moves the streaks in the tail

            struct Varyings
            {
                float4 position : SV_POSITION;
                float2 local : TEXCOORD0;   // along the tail (0 the head, 1 its end) and across it, in tail lengths
                float height : TEXCOORD1;
            };

            static const float2 Corners[6] = { float2(0, 0), float2(0, 1), float2(1, 0), float2(1, 0), float2(0, 1), float2(1, 1) };

            Varyings Vert(uint id : SV_VertexID)
            {
                Varyings o;
                float2 corner = Corners[id % 6];
                o.local = float2(lerp(-0.3, 1.05, corner.x), lerp(-0.5, 0.5, corner.y));
                float3 side = cross(_CometHead.xyz, _CometTail.xyz);
                float3 d = _CometHead.xyz + (_CometTail.xyz * o.local.x + side * o.local.y) * _CometHead.w;
                o.position = mul(UNITY_MATRIX_VP, float4(d, 0.0));  // (w 0: a direction, so the camera's position does not matter)
                #if UNITY_REVERSED_Z
                o.position.z = 0.0;
                #else
                o.position.z = o.position.w;
                #endif
                o.height = d.y;
                return o;
            }

            float Hash(float n)
            {
                return frac(sin(n * 127.1) * 43758.5453);
            }

            float Noise(float x)
            {
                float i = floor(x), f = frac(x);
                return lerp(Hash(i), Hash(i + 1.0), f * f * (3.0 - 2.0 * f));
            }

            float4 Frag(Varyings i) : SV_Target
            {
                float x = i.local.x, y = i.local.y;
                float along = saturate(x);

                // The head: a small bright middle in a soft round glow
                float r = length(i.local);
                float middle = exp(-r * r * 9000.0);
                float glow = 0.55 * exp(-r * 48.0) + 0.10 * exp(-r * 15.0);

                // The dust tail: widens and bends to one side, softly streaked lengthways
                float bend = _CometTail.w * along * along;
                float width = 0.012 + 0.11 * along;
                float across = (y - bend) / width;
                float streaks = 0.78 + 0.22 * Noise(across * 4.0 + 40.0 + _CometColour.w * 50.0);
                float starts = smoothstep(-0.012, 0.02, x);
                float dust = 0.36 * exp(-across * across * 1.6) * exp(-along * 2.6) * streaks * starts;

                // The gas tail: straight, thin and blue
                float gasWidth = 0.006 + 0.022 * along;
                float gasAcross = y / gasWidth;
                float gas = 0.22 * exp(-gasAcross * gasAcross) * exp(-along * 1.9) * starts;

                float3 colour = float3(0.95, 0.98, 1.0) * middle * 1.3 + float3(0.62, 0.85, 1.0) * glow
                    + float3(0.85, 0.88, 0.95) * dust + float3(0.35, 0.6, 1.0) * gas;

                // Nothing left at the quad's edges, and fading into the haze at the horizon
                float edge = smoothstep(1.05, 0.7, x) * smoothstep(-0.3, -0.18, x) * smoothstep(0.5, 0.36, abs(y));
                colour *= edge * smoothstep(0.0, 0.16, i.height);
                return float4(colour * _CometColour.rgb, 0.0);
            }
            ENDCG
        }
    }
}

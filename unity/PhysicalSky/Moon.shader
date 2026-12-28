// Moon for ValheimSkies (Hidden/ValheimSkies/Moon in the valheim_physical_sky bundle): MagicMike's moon picture drawn
// on the sky opposite the sun, right after the skybox (so the game's clouds pass in front of it), on one quad placed on
// the sky by direction. Our own code.
Shader "Hidden/ValheimSkies/Moon"
{
    Properties
    {
        _MainTex ("Moon", 2D) = "black" {}
    }
    SubShader
    {
        Tags { "Queue" = "Background" "RenderType" = "Background" "PreviewType" = "Skybox" }
        Pass
        {
            ZTest LEqual
            ZWrite Off
            Cull Off
            Blend One OneMinusSrcAlpha

            CGPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag
            #pragma target 3.0
            #include "UnityCG.cginc"

            sampler2D _MainTex;
            float4 _MoonDir;    // xyz: the moon's direction
            float4 _MoonShape;  // x: tangent of the moon's radius, y: brightness, z: glow, w: how much shows (night, weather)

            static const float Reach = 4.0;     // how far the quad goes, in moon radii (the glow has faded to nothing by then)
            static const float2 Corners[6] = { float2(-1, -1), float2(-1, 1), float2(1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };

            struct Varyings
            {
                float4 position : SV_POSITION;
                float2 local : TEXCOORD0;   // across the moon's face and up it, in moon radii
            };

            Varyings Vert(uint id : SV_VertexID)
            {
                Varyings o;
                o.local = Corners[id % 6] * Reach;

                // The moon's face, kept upright against the world's up
                float3 m = normalize(_MoonDir.xyz);
                float3 up = abs(m.y) > 0.999 ? float3(0, 0, 1) : float3(0, 1, 0);
                float3 right = normalize(cross(up, m));
                float3 faceUp = cross(m, right);
                float3 d = m + (right * o.local.x + faceUp * o.local.y) * _MoonShape.x;

                o.position = mul(UNITY_MATRIX_VP, float4(d, 0.0));  // (w 0: a direction, so the camera's position does not matter)
                #if UNITY_REVERSED_Z
                o.position.z = 0.0;
                #else
                o.position.z = o.position.w;
                #endif
                return o;
            }

            float4 Frag(Varyings i) : SV_Target
            {
                float2 local = i.local;
                float inside = all(abs(local) <= 1.0) ? 1.0 : 0.0;
                float4 tex = tex2D(_MainTex, saturate(local * 0.5 + 0.5)) * inside;

                // A soft glow around it, in the moon's own colour
                float r = length(local);
                float glow = _MoonShape.z * 0.35 * exp(-max(r - 0.9, 0.0) * 2.5) * saturate(1.0 - tex.a);
                float3 glowColour = float3(0.95, 0.9, 0.8);

                float show = _MoonShape.w;
                float3 rgb = (tex.rgb * tex.a * _MoonShape.y + glowColour * glow) * show;
                return float4(rgb, tex.a * show);
            }
            ENDCG
        }
    }
}

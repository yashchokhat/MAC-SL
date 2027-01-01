// Copyright (c) 2026 Saivion Hayes
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, and distribute the Software as part of
// an application, website, or product, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// Commons Clause Restriction
//
// You may use this Software, including for any commercial purpose, so long as
// you do not sell, sublicense, or redistribute the components themselves, whether
// alone, in a bundle, or as a ported version.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

// Adapted for the direct swiftc build. Metal compiles this app's shader at runtime.
import SwiftUI
import MetalKit

struct ThinkingOrb: View {
  @Environment(\.accessibilityReduceMotion) private var reduced
  @ViewState private var renderer: OrbPipeline?
  var body: some View {
    ZStack {
      if let renderer {
        OrbSurface(renderer: renderer, reduced: reduced)
      } else {
        Circle().fill(RadialGradient(colors: [.indigo, .black], center: .center,
                                     startRadius: 0, endRadius: 28))
          .overlay(Circle().stroke(AngularGradient(colors: [.blue, .pink, .orange, .blue],
                                                   center: .center), lineWidth: 1))
          .overlay(Image(systemName: "waveform").foregroundStyle(.white)).padding(3)
      }
    }
    .frame(width: 66, height: 66).allowsHitTesting(false).accessibilityHidden(true)
    .task { renderer = await OrbPipeline.cached.value }
  }
}

private struct OrbSurface: NSViewRepresentable {
  let renderer: OrbPipeline
  let reduced: Bool

  func makeNSView(context: Context) -> OrbView {
    let view = OrbView(frame: .zero, device: renderer.device)
    view.renderer = renderer
    view.layer?.isOpaque = false
    view.clearColor = MTLClearColorMake(0, 0, 0, 0)
    view.preferredFramesPerSecond = 60
    return view
  }

  func updateNSView(_ view: OrbView, context: Context) {
    view.isPaused = reduced
    view.enableSetNeedsDisplay = reduced
    if reduced { view.needsDisplay = true }
  }

  static func dismantleNSView(_ view: OrbView, coordinator: ()) { view.isPaused = true }
}

private final class OrbView: MTKView {
  var renderer: OrbPipeline?
  private let start = CACurrentMediaTime()
  override func draw(_ dirtyRect: NSRect) {
    guard let renderer, let descriptor = currentRenderPassDescriptor, let drawable = currentDrawable,
          let buffer = renderer.queue.makeCommandBuffer(),
          let encoder = buffer.makeRenderCommandEncoder(descriptor: descriptor) else { return }
    var uniforms = SIMD4<Float>(Float(drawable.texture.width), Float(drawable.texture.height),
                                isPaused ? 0 : Float(CACurrentMediaTime() - start), 0)
    encoder.setRenderPipelineState(renderer.pipeline)
    encoder.setFragmentBytes(&uniforms, length: MemoryLayout.size(ofValue: uniforms), index: 0)
    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    encoder.endEncoding()
    buffer.present(drawable)
    buffer.commit()
  }
}

private final class OrbPipeline: @unchecked Sendable {
  static let cached = Task.detached(priority: .userInitiated) { try? OrbPipeline() }
  let device: MTLDevice
  let queue: MTLCommandQueue
  let pipeline: MTLRenderPipelineState

  private init?() throws {
    guard let gpu = MTLCreateSystemDefaultDevice(), let commands = gpu.makeCommandQueue() else { return nil }
    device = gpu
    queue = commands
    let library = try gpu.makeLibrary(source: Self.source, options: nil)
    let descriptor = MTLRenderPipelineDescriptor()
    descriptor.vertexFunction = library.makeFunction(name: "orbVertex")
    descriptor.fragmentFunction = library.makeFunction(name: "orbFragment")
    descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
    pipeline = try gpu.makeRenderPipelineState(descriptor: descriptor)
  }

  private static let source = """
#include <metal_stdlib>
using namespace metal;

vertex float4 orbVertex(uint id [[vertex_id]]) {
  return float4(id == 1 ? 3.0 : -1.0, id == 2 ? 3.0 : -1.0, 0, 1);
}
constant float3 bands[] = {float3(43,92,255)/255., float3(255,79,163)/255.,
                           float3(255,106,43)/255., float3(227,23,10)/255.};
constant float3 cool = float3(77,138,255)/255.;
constant float3 warm = float3(255,74,26)/255.;

static float lobe(float2 n, float2 dir, float cut, float power) {
  return pow(saturate((dot(n, normalize(dir)) - cut) / (1.0 - cut)), power);
}
static float3 interior(float2 p, float t) {
  float env = pow(saturate(1.0 - p.x * p.x), 1.75);
  float drift = t * 2.4, total = 0, dominant = 0;
  float3 spectral = 0;
  for (int i = 0; i < 4; i++) {
    float c = float(i) - 1.5;
    float amp = 0.266 * (1.0 - abs(c) * 0.055) * (0.82 + 0.18 * sin(t * 0.48 + c * 1.1));
    float wave = sin(p.x * 1.45 * (1.0 + c * 0.05) + drift + c * 2.05);
    float bw = 0.115 * (1.0 + abs(c) * 0.55);
    float d = p.y - env * amp * wave;
    float w = exp(-d * d / (bw * bw)) * env;
    spectral += bands[i] * w * w;
    dominant += w * w;
    total += w;
  }
  spectral /= max(dominant, 0.0001);
  float crest = p.y - env * 0.266 * sin(p.x * 1.45 + drift);
  float3 col = float3(18,8,46)/255. * smoothstep(-0.82,0.82,p.y) * 0.08;
  col += spectral * (1.0 - exp(-total * 0.7)) * env * 1.14;
  col += exp(-crest * crest / 0.0028) * env * 0.18;
  col /= 1.0 + col * 0.19;
  col = mix(col, float3(1), 0.022 * smoothstep(0.15,1.15,dot(p,float2(-0.32,0.78))));
  col *= 1.0 - 0.034 * smoothstep(-0.1,1.2,dot(p,float2(0.45,-0.62)));
  col *= 1.0 - 0.022 * smoothstep(0.72,1.08,length(p));
  return saturate(col);
}
fragment half4 orbFragment(float4 pos [[position]], constant float4 &u [[buffer(0)]]) {
  float m = min(u.x,u.y), px = 1.0/m, t = u.z*1.311;
  float2 uv = (pos.xy - 0.5*u.xy) * float2(1,-1) / m;
  float2 p = uv / 0.45;
  float pd = length(p);
  float2 n = pd > 0.0001 ? p / pd : float2(0,1);
  float mask = 1.0 - smoothstep(0.45-px,0.45+px,length(uv));
  if (mask == 0) return half4(0);
  float depth = max(1.0-pd,0.0);
  float d = 1.0 - saturate(depth / (0.05 + 0.42 * 0.72));
  float profile = pow(1.0-sqrt(max(1.0-d*d,0.0)),0.68);
  float2 rp = p - n * (1.15 * 0.5 * profile);
  float3 col = interior(rp,t);
  float split = 0.14 * 0.72 * 0.5 * profile;
  if (split > 0.0008) {
    col.r = interior(rp-n*split,t).r;
    col.b = interior(rp+n*split,t).b;
  }
  float rim = pow(1.0-smoothstep(0.0,0.026+0.075*0.72,depth),1.8)*mask;
  col = mix(col,float3(1),rim*0.14);
  float disp = rim*0.72*1.12;
  col = mix(col,cool,disp*lobe(n,float2(0.84,0.54),-0.32,1.8));
  col = mix(col,warm,disp*lobe(n,float2(-0.62,-0.78),-0.28,2.0));
  col *= 1.0-rim*0.12*max(dot(n,float2(0.45,-0.89)),0.0);
  col = mix(col,float3(1),saturate(rim*lobe(n,float2(-0.68,0.73),0.2,2.8)*0.36*1.4));
  col = mix(col,cool,saturate(rim*lobe(n,float2(0.74,-0.67),0.4,3.6)*0.36));
  col = saturate(col*2.15);
  col = saturate(mix(float3(dot(col,float3(0.2126,0.7152,0.0722))),col,1.32));
  return half4(half3(col*mask),half(mask));
}
"""
}

import AppKit
import SwiftUI

struct OllamaLogo: View {
  var size: CGFloat = 22
  var active: Bool = true
  var body: some View {
    // Official-style filled Ollama llama silhouette
    ZStack {
      Path { p in
        let s = size
        // Iconic rounded llama head with tall curved ears
        p.move(to: CGPoint(x: s * 0.25, y: s * 0.88))
        p.addQuadCurve(to: CGPoint(x: s * 0.21, y: s * 0.54), control: CGPoint(x: s * 0.16, y: s * 0.72))
        p.addQuadCurve(to: CGPoint(x: s * 0.27, y: s * 0.12), control: CGPoint(x: s * 0.18, y: s * 0.24))
        p.addQuadCurve(to: CGPoint(x: s * 0.42, y: s * 0.30), control: CGPoint(x: s * 0.37, y: s * 0.10))
        p.addQuadCurve(to: CGPoint(x: s * 0.58, y: s * 0.30), control: CGPoint(x: s * 0.50, y: s * 0.26))
        p.addQuadCurve(to: CGPoint(x: s * 0.73, y: s * 0.12), control: CGPoint(x: s * 0.63, y: s * 0.10))
        p.addQuadCurve(to: CGPoint(x: s * 0.79, y: s * 0.54), control: CGPoint(x: s * 0.82, y: s * 0.24))
        p.addQuadCurve(to: CGPoint(x: s * 0.75, y: s * 0.88), control: CGPoint(x: s * 0.84, y: s * 0.72))
        p.addQuadCurve(to: CGPoint(x: s * 0.25, y: s * 0.88), control: CGPoint(x: s * 0.50, y: s * 0.94))
        p.closeSubpath()
      }
      .fill(active ? Color.white : Color.muted)
      // Eyes & snout cutouts
      HStack(spacing: size * 0.18) {
        Circle().fill(Color(hex: 0x0B1220)).frame(width: size * 0.09, height: size * 0.09)
        Circle().fill(Color(hex: 0x0B1220)).frame(width: size * 0.09, height: size * 0.09)
      }
      .offset(y: -size * 0.02)
      Path { p in
        let s = size
        p.move(to: CGPoint(x: s * 0.44, y: s * 0.62))
        p.addLine(to: CGPoint(x: s * 0.56, y: s * 0.62))
        p.addLine(to: CGPoint(x: s * 0.50, y: s * 0.69))
        p.closeSubpath()
      }
      .fill(Color(hex: 0x0B1220))
      Path { p in
        let s = size
        p.move(to: CGPoint(x: s * 0.50, y: s * 0.69))
        p.addQuadCurve(to: CGPoint(x: s * 0.41, y: s * 0.74), control: CGPoint(x: s * 0.46, y: s * 0.75))
        p.move(to: CGPoint(x: s * 0.50, y: s * 0.69))
        p.addQuadCurve(to: CGPoint(x: s * 0.59, y: s * 0.74), control: CGPoint(x: s * 0.54, y: s * 0.75))
      }
      .stroke(Color(hex: 0x0B1220), style: StrokeStyle(lineWidth: max(1.0, size * 0.045), lineCap: .round))
    }
    .frame(width: size, height: size)
  }
}

struct VLLMLogo: View {
  var size: CGFloat = 22
  var active: Bool = true
  var body: some View {
    // Official vLLM dual-wing chevron (#FDB515 gold left, #30A2FF cobalt right)
    ZStack {
      Path { p in
        let s = size
        p.move(to: CGPoint(x: s * 0.12, y: s * 0.18))
        p.addLine(to: CGPoint(x: s * 0.46, y: s * 0.86))
        p.addLine(to: CGPoint(x: s * 0.52, y: s * 0.72))
        p.addLine(to: CGPoint(x: s * 0.34, y: s * 0.18))
        p.closeSubpath()
      }
      .fill(active ? Color(hex: 0xFDB515) : Color.muted)
      Path { p in
        let s = size
        p.move(to: CGPoint(x: s * 0.46, y: s * 0.86))
        p.addLine(to: CGPoint(x: s * 0.88, y: s * 0.14))
        p.addLine(to: CGPoint(x: s * 0.64, y: s * 0.14))
        p.addLine(to: CGPoint(x: s * 0.46, y: s * 0.56))
        p.closeSubpath()
      }
      .fill(active ? Color(hex: 0x30A2FF) : Color.muted.opacity(0.75))
    }
    .frame(width: size, height: size)
  }
}

struct LLMProviderLogo: View {
  let provider: LLMProvider
  var size: CGFloat = 36
  var active: Bool = true
  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        .fill(
          LinearGradient(
            colors: active
              ? [
                (provider == .ollama ? Color.neon : Color(hex: 0xFDB515)).opacity(0.24),
                Color(hex: 0x0C1320),
              ]
              : [Color.white.opacity(0.06), Color(hex: 0x10141B)],
            startPoint: .topLeading, endPoint: .bottomTrailing))
      RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
        .stroke(
          active
            ? (provider == .ollama ? Color.neon : Color(hex: 0xFDB515)).opacity(0.65)
            : Color.white.opacity(0.14),
          lineWidth: 0.9)
      if provider == .ollama {
        OllamaLogo(size: size * 0.64, active: active)
      } else {
        VLLMLogo(size: size * 0.60, active: active)
      }
    }
    .frame(width: size, height: size)
  }
}

/// Official-style brand mark for each LLM model family.
struct ModelFamilyLogo: View {
  let modelID: String
  var size: CGFloat = 34

  private var lower: String { modelID.lowercased() }

  private var accent: Color {
    if lower.contains("qwen") { return Color(hex: 0x615CED) }
    if lower.contains("llama") { return Color(hex: 0x0081FB) }
    if lower.contains("deepseek") { return Color(hex: 0x4D6BFE) }
    if lower.contains("gemma") { return Color(hex: 0x4285F4) }
    if lower.contains("mistral") { return Color(hex: 0xFA520F) }
    if lower.contains("phi") { return Color(hex: 0x00A4EF) }
    if lower.contains("smollm") { return Color(hex: 0xFFD21E) }
    if lower.contains("llava") { return Color(hex: 0xEF4444) }
    if lower.contains("embed") || lower.contains("bge") { return Color(hex: 0x14B8A6) }
    return Color.neon
  }

  var body: some View {
    let s = size
    ZStack {
      RoundedRectangle(cornerRadius: s * 0.28, style: .continuous)
        .fill(
          LinearGradient(
            colors: [accent.opacity(0.24), Color(hex: 0x0C121D)],
            startPoint: .topLeading, endPoint: .bottomTrailing))
      RoundedRectangle(cornerRadius: s * 0.28, style: .continuous)
        .stroke(accent.opacity(0.55), lineWidth: 0.9)

      if lower.contains("gemma") {
        // Google Gemma / Gemini 4-point spark
        GeminiSparkLogo(size: s * 0.56)
      } else if lower.contains("mistral") {
        // Official Mistral 5-stripe stepped pixel M
        VStack(spacing: s * 0.03) {
          HStack(spacing: s * 0.22) {
            Rectangle().fill(Color(hex: 0xFFD800)).frame(width: s * 0.12, height: s * 0.09)
            Rectangle().fill(Color(hex: 0xFFD800)).frame(width: s * 0.12, height: s * 0.09)
          }
          HStack(spacing: s * 0.06) {
            Rectangle().fill(Color(hex: 0xFFAF00)).frame(width: s * 0.16, height: s * 0.09)
            Rectangle().fill(Color(hex: 0xFFAF00)).frame(width: s * 0.16, height: s * 0.09)
          }
          Rectangle().fill(Color(hex: 0xFF8205)).frame(width: s * 0.46, height: s * 0.09)
          HStack(spacing: s * 0.04) {
            Rectangle().fill(Color(hex: 0xFA520F)).frame(width: s * 0.12, height: s * 0.09)
            Rectangle().fill(Color(hex: 0xFA520F)).frame(width: s * 0.12, height: s * 0.09)
            Rectangle().fill(Color(hex: 0xFA520F)).frame(width: s * 0.12, height: s * 0.09)
          }
          HStack(spacing: s * 0.22) {
            Rectangle().fill(Color(hex: 0xE10500)).frame(width: s * 0.12, height: s * 0.09)
            Rectangle().fill(Color(hex: 0xE10500)).frame(width: s * 0.12, height: s * 0.09)
          }
        }
      } else if lower.contains("phi") {
        // Official Microsoft 4-tile square mark
        VStack(spacing: s * 0.05) {
          HStack(spacing: s * 0.05) {
            Rectangle().fill(Color(hex: 0xF25022)).frame(width: s * 0.22, height: s * 0.22)
            Rectangle().fill(Color(hex: 0x7FBA00)).frame(width: s * 0.22, height: s * 0.22)
          }
          HStack(spacing: s * 0.05) {
            Rectangle().fill(Color(hex: 0x00A4EF)).frame(width: s * 0.22, height: s * 0.22)
            Rectangle().fill(Color(hex: 0xFFB900)).frame(width: s * 0.22, height: s * 0.22)
          }
        }
      } else if lower.contains("deepseek") {
        // Official DeepSeek royal-blue whale silhouette
        ZStack {
          Path { p in
            p.move(to: CGPoint(x: s * 0.18, y: s * 0.56))
            p.addQuadCurve(to: CGPoint(x: s * 0.44, y: s * 0.30), control: CGPoint(x: s * 0.20, y: s * 0.28))
            p.addQuadCurve(to: CGPoint(x: s * 0.72, y: s * 0.46), control: CGPoint(x: s * 0.62, y: s * 0.30))
            p.addLine(to: CGPoint(x: s * 0.84, y: s * 0.36))
            p.addQuadCurve(to: CGPoint(x: s * 0.78, y: s * 0.64), control: CGPoint(x: s * 0.88, y: s * 0.54))
            p.addQuadCurve(to: CGPoint(x: s * 0.44, y: s * 0.72), control: CGPoint(x: s * 0.62, y: s * 0.76))
            p.addQuadCurve(to: CGPoint(x: s * 0.18, y: s * 0.56), control: CGPoint(x: s * 0.26, y: s * 0.70))
            p.closeSubpath()
          }
          .fill(Color(hex: 0x4D6BFE))
          Circle().fill(.white).frame(width: s * 0.08, height: s * 0.08)
            .offset(x: -s * 0.14, y: -s * 0.01)
        }
      } else if lower.contains("llama") {
        // Official Meta infinity loop
        Path { p in
          p.move(to: CGPoint(x: s * 0.50, y: s * 0.50))
          p.addCurve(
            to: CGPoint(x: s * 0.18, y: s * 0.50),
            control1: CGPoint(x: s * 0.38, y: s * 0.26),
            control2: CGPoint(x: s * 0.18, y: s * 0.28))
          p.addCurve(
            to: CGPoint(x: s * 0.50, y: s * 0.50),
            control1: CGPoint(x: s * 0.18, y: s * 0.72),
            control2: CGPoint(x: s * 0.38, y: s * 0.74))
          p.addCurve(
            to: CGPoint(x: s * 0.82, y: s * 0.50),
            control1: CGPoint(x: s * 0.62, y: s * 0.26),
            control2: CGPoint(x: s * 0.82, y: s * 0.28))
          p.addCurve(
            to: CGPoint(x: s * 0.50, y: s * 0.50),
            control1: CGPoint(x: s * 0.82, y: s * 0.72),
            control2: CGPoint(x: s * 0.62, y: s * 0.74))
        }
        .stroke(
          LinearGradient(colors: [Color(hex: 0x0081FB), Color(hex: 0x0064E0)], startPoint: .leading, endPoint: .trailing),
          style: StrokeStyle(lineWidth: s * 0.095, lineCap: .round, lineJoin: .round))
      } else if lower.contains("qwen") {
        // Official Qwen violet hexagon + swirl
        ZStack {
          Image(systemName: "hexagon.fill")
            .font(.system(size: s * 0.60))
            .foregroundStyle(
              LinearGradient(colors: [Color(hex: 0x8B5CF6), Color(hex: 0x4F46E5)], startPoint: .topLeading, endPoint: .bottomTrailing))
          Text("Q")
            .font(.system(size: s * 0.32, weight: .black, design: .rounded))
            .foregroundStyle(.white)
        }
      } else if lower.contains("smollm") {
        // HuggingFace gold badge
        ZStack {
          Circle().fill(Color(hex: 0xFFD21E)).frame(width: s * 0.58, height: s * 0.58)
          VStack(spacing: s * 0.06) {
            HStack(spacing: s * 0.14) {
              Circle().fill(Color(hex: 0x1A1A1A)).frame(width: s * 0.08, height: s * 0.08)
              Circle().fill(Color(hex: 0x1A1A1A)).frame(width: s * 0.08, height: s * 0.08)
            }
            Path { p in
              p.move(to: CGPoint(x: s * 0.38, y: s * 0.56))
              p.addQuadCurve(to: CGPoint(x: s * 0.62, y: s * 0.56), control: CGPoint(x: s * 0.50, y: s * 0.66))
            }
            .stroke(Color(hex: 0x1A1A1A), style: StrokeStyle(lineWidth: s * 0.055, lineCap: .round))
            .frame(width: s, height: s)
            .offset(y: -s * 0.50)
          }
        }
      } else if lower.contains("llava") {
        Image(systemName: "eye.circle.fill")
          .font(.system(size: s * 0.54))
          .foregroundStyle(Color(hex: 0xEF4444))
      } else if lower.contains("embed") || lower.contains("bge") {
        Image(systemName: "point.3.connected.trianglepath.dotted")
          .font(.system(size: s * 0.48, weight: .semibold))
          .foregroundStyle(Color(hex: 0x14B8A6))
      } else {
        GeminiSparkLogo(size: s * 0.50)
      }
    }
    .frame(width: s, height: s)
  }
}

enum LLMProvider: String, CaseIterable, Identifiable {
  case ollama
  case vllm

  var id: String { rawValue }
  var title: String { self == .ollama ? "Ollama" : "vLLM" }
  var port: Int { self == .ollama ? 11434 : 8000 }
  var endpoint: String {
    self == .ollama ? "http://127.0.0.1:11434" : "http://127.0.0.1:8000/v1"
  }
}

enum LLMSortOption: String, CaseIterable, Identifiable {
  case recommended = "Recommended"
  case sizeAsc = "Size: Low → High"
  case sizeDesc = "Size: High → Low"
  case paramsAsc = "Params (B): Low → High"
  case paramsDesc = "Params (B): High → Low"
  case latest = "Latest"
  var id: String { rawValue }
}

struct LLMCatalogModel: Identifiable, Hashable {
  let id: String
  let name: String
  let params: String
  let sizeLabel: String
  let minRAMGiB: Int
  let category: String
  let summary: String
  let provider: LLMProvider

  var paramsB: Double {
    let clean = params.uppercased().replacingOccurrences(of: "B", with: "")
      .trimmingCharacters(in: .whitespaces)
    return Double(clean) ?? 0
  }

  var sizeMB: Double {
    let upper = sizeLabel.uppercased()
    let numStr = upper.replacingOccurrences(of: "GB", with: "")
      .replacingOccurrences(of: "MB", with: "")
      .trimmingCharacters(in: .whitespaces)
    let val = Double(numStr) ?? 0
    return upper.contains("GB") ? val * 1024.0 : val
  }

  /// Higher = newer model generation (for "Latest" sort).
  var releaseRank: Int {
    let s = id.lowercased()
    if s.contains("gemma3") || s.contains("gemma-3") { return 100 }
    if s.contains("deepseek-r1") { return 95 }
    if s.contains("phi4") || s.contains("phi-4") { return 92 }
    if s.contains("llama3.3") { return 90 }
    if s.contains("mistral-small") { return 88 }
    if s.contains("qwen2.5-coder") { return 85 }
    if s.contains("qwen2.5") { return 84 }
    if s.contains("llama3.2") { return 80 }
    if s.contains("bge-m3") { return 78 }
    if s.contains("llama3.1") { return 75 }
    if s.contains("smollm2") { return 72 }
    if s.contains("gemma2") { return 70 }
    if s.contains("mistral") { return 60 }
    if s.contains("llava") { return 55 }
    if s.contains("codellama") { return 50 }
    return 40
  }

  static let ollamaCatalog: [LLMCatalogModel] = [
    LLMCatalogModel(id: "qwen2.5:0.5b", name: "Qwen 2.5", params: "0.5B", sizeLabel: "398 MB", minRAMGiB: 2, category: "General", summary: "Ultra-fast compact multilingual model", provider: .ollama),
    LLMCatalogModel(id: "llama3.2:1b", name: "Llama 3.2", params: "1B", sizeLabel: "1.3 GB", minRAMGiB: 3, category: "General", summary: "Meta lightweight edge instruct model", provider: .ollama),
    LLMCatalogModel(id: "gemma3:1b", name: "Gemma 3", params: "1B", sizeLabel: "815 MB", minRAMGiB: 2, category: "General", summary: "Google compact open-weights model", provider: .ollama),
    LLMCatalogModel(id: "deepseek-r1:1.5b", name: "DeepSeek-R1", params: "1.5B", sizeLabel: "1.1 GB", minRAMGiB: 3, category: "Reasoning", summary: "Distilled chain-of-thought reasoning", provider: .ollama),
    LLMCatalogModel(id: "qwen2.5:1.5b", name: "Qwen 2.5", params: "1.5B", sizeLabel: "986 MB", minRAMGiB: 3, category: "General", summary: "Balanced speed and quality", provider: .ollama),
    LLMCatalogModel(id: "qwen2.5-coder:1.5b", name: "Qwen 2.5 Coder", params: "1.5B", sizeLabel: "986 MB", minRAMGiB: 3, category: "Coding", summary: "Fast local code completion & CLI help", provider: .ollama),
    LLMCatalogModel(id: "smollm2:1.7b", name: "SmolLM2", params: "1.7B", sizeLabel: "1.8 GB", minRAMGiB: 3, category: "General", summary: "HuggingFace compact instruct LLM", provider: .ollama),
    LLMCatalogModel(id: "llama3.2:3b", name: "Llama 3.2", params: "3B", sizeLabel: "2.0 GB", minRAMGiB: 4, category: "General", summary: "Great daily chat & summarization", provider: .ollama),
    LLMCatalogModel(id: "qwen2.5:3b", name: "Qwen 2.5", params: "3B", sizeLabel: "1.9 GB", minRAMGiB: 4, category: "General", summary: "Strong instruction following at 3B", provider: .ollama),
    LLMCatalogModel(id: "qwen2.5-coder:3b", name: "Qwen 2.5 Coder", params: "3B", sizeLabel: "1.9 GB", minRAMGiB: 4, category: "Coding", summary: "Compact coding assistant", provider: .ollama),
    LLMCatalogModel(id: "phi4-mini", name: "Phi-4 Mini", params: "3.8B", sizeLabel: "2.5 GB", minRAMGiB: 6, category: "Reasoning", summary: "Microsoft high-density logic model", provider: .ollama),
    LLMCatalogModel(id: "gemma3:4b", name: "Gemma 3", params: "4B", sizeLabel: "3.3 GB", minRAMGiB: 6, category: "Vision", summary: "Multimodal text + image model", provider: .ollama),
    LLMCatalogModel(id: "qwen2.5:7b", name: "Qwen 2.5", params: "7B", sizeLabel: "4.7 GB", minRAMGiB: 8, category: "General", summary: "High-quality multilingual 7B", provider: .ollama),
    LLMCatalogModel(id: "qwen2.5-coder:7b", name: "Qwen 2.5 Coder", params: "7B", sizeLabel: "4.7 GB", minRAMGiB: 8, category: "Coding", summary: "Top-tier local coding & debugging", provider: .ollama),
    LLMCatalogModel(id: "deepseek-r1:7b", name: "DeepSeek-R1", params: "7B", sizeLabel: "4.7 GB", minRAMGiB: 8, category: "Reasoning", summary: "Strong reasoning & math steps", provider: .ollama),
    LLMCatalogModel(id: "mistral:7b", name: "Mistral", params: "7B", sizeLabel: "4.1 GB", minRAMGiB: 8, category: "General", summary: "Classic fast open-weights 7B", provider: .ollama),
    LLMCatalogModel(id: "codellama:7b", name: "CodeLlama", params: "7B", sizeLabel: "3.8 GB", minRAMGiB: 8, category: "Coding", summary: "Meta code generation model", provider: .ollama),
    LLMCatalogModel(id: "llama3.1:8b", name: "Llama 3.1", params: "8B", sizeLabel: "4.9 GB", minRAMGiB: 8, category: "General", summary: "Meta flagship 8B with 128k context", provider: .ollama),
    LLMCatalogModel(id: "deepseek-r1:8b", name: "DeepSeek-R1", params: "8B", sizeLabel: "4.9 GB", minRAMGiB: 8, category: "Reasoning", summary: "Llama-distilled R1 reasoning model", provider: .ollama),
    LLMCatalogModel(id: "gemma2:9b", name: "Gemma 2", params: "9B", sizeLabel: "5.4 GB", minRAMGiB: 10, category: "General", summary: "Strong writing & comprehension", provider: .ollama),
    LLMCatalogModel(id: "llava:7b", name: "LLaVA", params: "7B", sizeLabel: "4.7 GB", minRAMGiB: 8, category: "Vision", summary: "Visual question answering model", provider: .ollama),
    LLMCatalogModel(id: "gemma3:12b", name: "Gemma 3", params: "12B", sizeLabel: "8.1 GB", minRAMGiB: 12, category: "Vision", summary: "High-accuracy multimodal 12B", provider: .ollama),
    LLMCatalogModel(id: "qwen2.5:14b", name: "Qwen 2.5", params: "14B", sizeLabel: "9.0 GB", minRAMGiB: 16, category: "General", summary: "Near-cloud quality on 24–32 GB Macs", provider: .ollama),
    LLMCatalogModel(id: "qwen2.5-coder:14b", name: "Qwen 2.5 Coder", params: "14B", sizeLabel: "9.0 GB", minRAMGiB: 16, category: "Coding", summary: "Heavy coding & refactoring 14B", provider: .ollama),
    LLMCatalogModel(id: "deepseek-r1:14b", name: "DeepSeek-R1", params: "14B", sizeLabel: "9.0 GB", minRAMGiB: 16, category: "Reasoning", summary: "Deep reasoning & coding analysis", provider: .ollama),
    LLMCatalogModel(id: "phi4:14b", name: "Phi-4", params: "14B", sizeLabel: "9.1 GB", minRAMGiB: 16, category: "Reasoning", summary: "Microsoft flagship 14B STEM model", provider: .ollama),
    LLMCatalogModel(id: "mistral-small:24b", name: "Mistral Small", params: "24B", sizeLabel: "14 GB", minRAMGiB: 24, category: "General", summary: "High-throughput 24B instruct", provider: .ollama),
    LLMCatalogModel(id: "gemma3:27b", name: "Gemma 3", params: "27B", sizeLabel: "17 GB", minRAMGiB: 28, category: "Vision", summary: "Large multimodal Gemma 3", provider: .ollama),
    LLMCatalogModel(id: "qwen2.5:32b", name: "Qwen 2.5", params: "32B", sizeLabel: "19 GB", minRAMGiB: 32, category: "General", summary: "Workstation-class multilingual LLM", provider: .ollama),
    LLMCatalogModel(id: "qwen2.5-coder:32b", name: "Qwen 2.5 Coder", params: "32B", sizeLabel: "19 GB", minRAMGiB: 32, category: "Coding", summary: "Pro-grade local code model", provider: .ollama),
    LLMCatalogModel(id: "deepseek-r1:32b", name: "DeepSeek-R1", params: "32B", sizeLabel: "19 GB", minRAMGiB: 32, category: "Reasoning", summary: "Workstation reasoning powerhouse", provider: .ollama),
    LLMCatalogModel(id: "llama3.3:70b", name: "Llama 3.3", params: "70B", sizeLabel: "43 GB", minRAMGiB: 64, category: "General", summary: "Server-class 70B (64 GB+ unified RAM)", provider: .ollama),
    LLMCatalogModel(id: "nomic-embed-text", name: "Nomic Embed", params: "0.14B", sizeLabel: "274 MB", minRAMGiB: 2, category: "Embedding", summary: "Fast RAG & vector embeddings", provider: .ollama),
    LLMCatalogModel(id: "mxbai-embed-large", name: "MxBai Embed", params: "0.33B", sizeLabel: "670 MB", minRAMGiB: 2, category: "Embedding", summary: "High-precision semantic search vectors", provider: .ollama),
    LLMCatalogModel(id: "bge-m3", name: "BGE-M3", params: "0.57B", sizeLabel: "1.2 GB", minRAMGiB: 2, category: "Embedding", summary: "Multilingual dense + sparse embeddings", provider: .ollama),
  ]

  static let vllmCatalog: [LLMCatalogModel] = [
    LLMCatalogModel(id: "Qwen/Qwen2.5-0.5B-Instruct", name: "Qwen 2.5 Instruct", params: "0.5B", sizeLabel: "1.0 GB", minRAMGiB: 4, category: "General", summary: "Tiny OpenAI-compatible serving model", provider: .vllm),
    LLMCatalogModel(id: "meta-llama/Llama-3.2-1B-Instruct", name: "Llama 3.2 Instruct", params: "1B", sizeLabel: "2.5 GB", minRAMGiB: 4, category: "General", summary: "Fast HF instruct model", provider: .vllm),
    LLMCatalogModel(id: "Qwen/Qwen2.5-1.5B-Instruct", name: "Qwen 2.5 Instruct", params: "1.5B", sizeLabel: "3.1 GB", minRAMGiB: 6, category: "General", summary: "Compact balanced serving checkpoint", provider: .vllm),
    LLMCatalogModel(id: "deepseek-ai/DeepSeek-R1-Distill-Qwen-1.5B", name: "DeepSeek-R1 Distill", params: "1.5B", sizeLabel: "3.1 GB", minRAMGiB: 6, category: "Reasoning", summary: "Compact reasoning via vLLM", provider: .vllm),
    LLMCatalogModel(id: "Qwen/Qwen2.5-Coder-1.5B-Instruct", name: "Qwen 2.5 Coder", params: "1.5B", sizeLabel: "3.1 GB", minRAMGiB: 6, category: "Coding", summary: "Fast coding API endpoint", provider: .vllm),
    LLMCatalogModel(id: "meta-llama/Llama-3.2-3B-Instruct", name: "Llama 3.2 Instruct", params: "3B", sizeLabel: "6.4 GB", minRAMGiB: 8, category: "General", summary: "High-throughput 3B OpenAI endpoint", provider: .vllm),
    LLMCatalogModel(id: "Qwen/Qwen2.5-3B-Instruct", name: "Qwen 2.5 Instruct", params: "3B", sizeLabel: "6.2 GB", minRAMGiB: 8, category: "General", summary: "Reliable structured output & tools", provider: .vllm),
    LLMCatalogModel(id: "microsoft/Phi-4-mini-instruct", name: "Phi-4 Mini", params: "3.8B", sizeLabel: "7.6 GB", minRAMGiB: 10, category: "Reasoning", summary: "Efficient reasoning & STEM API", provider: .vllm),
    LLMCatalogModel(id: "google/gemma-3-4b-it", name: "Gemma 3 IT", params: "4B", sizeLabel: "8.2 GB", minRAMGiB: 12, category: "Vision", summary: "Multimodal Gemma 3 endpoint", provider: .vllm),
    LLMCatalogModel(id: "mistralai/Mistral-7B-Instruct-v0.3", name: "Mistral Instruct", params: "7B", sizeLabel: "14 GB", minRAMGiB: 16, category: "General", summary: "Production 7B OpenAI API server", provider: .vllm),
    LLMCatalogModel(id: "Qwen/Qwen2.5-7B-Instruct", name: "Qwen 2.5 Instruct", params: "7B", sizeLabel: "15 GB", minRAMGiB: 16, category: "General", summary: "Strong multilingual serving model", provider: .vllm),
    LLMCatalogModel(id: "Qwen/Qwen2.5-Coder-7B-Instruct", name: "Qwen 2.5 Coder", params: "7B", sizeLabel: "15 GB", minRAMGiB: 16, category: "Coding", summary: "Dedicated coding API server", provider: .vllm),
    LLMCatalogModel(id: "deepseek-ai/DeepSeek-R1-Distill-Llama-8B", name: "DeepSeek-R1 Distill", params: "8B", sizeLabel: "16 GB", minRAMGiB: 18, category: "Reasoning", summary: "8B reasoning API server", provider: .vllm),
    LLMCatalogModel(id: "meta-llama/Llama-3.1-8B-Instruct", name: "Llama 3.1 Instruct", params: "8B", sizeLabel: "16 GB", minRAMGiB: 18, category: "General", summary: "128k context flagship 8B", provider: .vllm),
    LLMCatalogModel(id: "Qwen/Qwen2.5-14B-Instruct", name: "Qwen 2.5 Instruct", params: "14B", sizeLabel: "29 GB", minRAMGiB: 32, category: "General", summary: "Workstation 14B serving endpoint", provider: .vllm),
    LLMCatalogModel(id: "deepseek-ai/DeepSeek-R1-Distill-Qwen-32B", name: "DeepSeek-R1 Distill", params: "32B", sizeLabel: "64 GB", minRAMGiB: 64, category: "Reasoning", summary: "Large reasoning server checkpoint", provider: .vllm),
    LLMCatalogModel(id: "BAAI/bge-m3", name: "BGE-M3", params: "0.57B", sizeLabel: "2.2 GB", minRAMGiB: 4, category: "Embedding", summary: "Multilingual embedding server", provider: .vllm),
  ]

  static func catalog(for provider: LLMProvider) -> [LLMCatalogModel] {
    provider == .ollama ? ollamaCatalog : vllmCatalog
  }
}

struct AILabView: View {
  @ObservedObject var store: Workspace
  @ObservedObject private var l10n = L10n.shared
  @Environment(\.accessibilityReduceMotion) private var reduce

  private let vmName = "ai-llm"
  private static let llmOSIDs = [
    "debian-13", "ubuntu-24.04", "debian-12", "ubuntu-22.04", "fedora-45", "rocky-9",
  ]
  private var llmCompatibleOS: [Distro] {
    let byId = Dictionary(uniqueKeysWithValues: Distro.all.map { ($0.id, $0) })
    return Self.llmOSIDs.compactMap { byId[$0] }
  }
  private var selectedOS: Distro {
    Distro.all.first { $0.id == selectedOSID } ?? Distro.all[0]
  }

  // 3-page VM setup wizard: 0 = Provider & Model, 1 = OS & Resources, 2 = Review & Launch
  @ViewState private var step = 0
  @ViewState private var provider: LLMProvider = .ollama
  @ViewState private var selectedCatalogID: String? = "qwen2.5:0.5b"
  @ViewState private var modelCategory = "All"
  @ViewState private var modelSort: LLMSortOption = .recommended
  @ViewState private var modelSearch = ""
  @ViewState private var customModelTag = ""
  @ViewState private var selectedOSID = "debian-13"
  @ViewState private var privateNetwork = false

  // Compute resources (Auto by default)
  @ViewState private var selectedProfile: Profile = .auto
  @ViewState private var cpu = 4
  @ViewState private var ram = 6
  @ViewState private var disk = 40

  // Existing VM status
  @ViewState private var installed = false
  @ViewState private var running = false
  @ViewState private var checkingStatus = false

  private var machine: Machine? { store.machines.first { $0.id == vmName } }
  private var vmRunning: Bool { machine?.running == true }
  private var maxCPU: Int { Profile.maxVMCPU }
  private var maxRAM: Int { Profile.maxVMRAM }
  private var effectiveReady: Bool { vmRunning && installed && running }

  private var chosenModelID: String {
    let custom = customModelTag.trimmingCharacters(in: .whitespacesAndNewlines)
    if !custom.isEmpty { return custom }
    return selectedCatalogID ?? ""
  }

  private var chosenCatalogModel: LLMCatalogModel? {
    guard let id = selectedCatalogID else { return nil }
    return LLMCatalogModel.catalog(for: provider).first { $0.id == id }
  }

  private var modelCategories: [String] {
    ["All", "General", "Coding", "Reasoning", "Vision", "Embedding"]
  }

  private var filteredCatalog: [LLMCatalogModel] {
    let q = modelSearch.trimmingCharacters(in: .whitespacesAndNewlines)
    let matched = LLMCatalogModel.catalog(for: provider).filter { m in
      let catOK = modelCategory == "All" || m.category == modelCategory
      let qOK =
        q.isEmpty || m.name.localizedCaseInsensitiveContains(q)
        || m.id.localizedCaseInsensitiveContains(q)
        || m.params.localizedCaseInsensitiveContains(q)
        || m.summary.localizedCaseInsensitiveContains(q)
      return catOK && qOK
    }
    switch modelSort {
    case .recommended: return matched
    case .sizeAsc: return matched.sorted { $0.sizeMB < $1.sizeMB }
    case .sizeDesc: return matched.sorted { $0.sizeMB > $1.sizeMB }
    case .paramsAsc: return matched.sorted { $0.paramsB < $1.paramsB }
    case .paramsDesc: return matched.sorted { $0.paramsB > $1.paramsB }
    case .latest:
      return matched.sorted {
        $0.releaseRank != $1.releaseRank ? $0.releaseRank > $1.releaseRank : $0.paramsB < $1.paramsB
      }
    }
  }

  private func profileSizes(_ p: Profile) -> (cpu: Int, ram: Int, disk: Int) {
    if p == .auto {
      let cores = Profile.hostCores
      let hostRAM = Profile.hostRAMGiB
      let reserveRAM = max(4, Int(Double(hostRAM) * 0.35))
      let runningRAM = store.machines.filter { $0.running && $0.id != vmName }.reduce(0) { $0 + $1.ram }
      let safeRAM = max(4, hostRAM - reserveRAM - runningRAM)
      let modelNeed = chosenCatalogModel?.minRAMGiB ?? (provider == .vllm ? 6 : 4)
      let c = max(2, min(maxCPU, provider == .vllm ? min(8, max(4, cores / 2)) : min(6, max(3, cores / 2))))
      let r = max(2, min(maxRAM, min(safeRAM, max(modelNeed, provider == .vllm ? 8 : 4))))
      let freeDisk = Profile.freeDiskGiB
      let targetDisk = max(32, modelNeed * 4 + (provider == .vllm ? 16 : 8))
      let d = max(24, min(min(128, targetDisk), max(24, ((freeDisk * 40) / 100 / 8) * 8)))
      return (c, r, d)
    }
    let base = p.sizes
    return (max(1, min(maxCPU, base.0)), max(2, min(maxRAM, base.1)), max(16, min(512, base.2)))
  }

  private var autoSummary: String {
    let s = profileSizes(.auto)
    let mNote = chosenCatalogModel.map { "\($0.name) \($0.params)" } ?? "Env only"
    return "Auto-tuned for \(Profile.hostCores)-core · \(Profile.hostRAMGiB) GiB Mac · \(mNote) → \(s.cpu)c / \(s.ram)G / \(s.disk)G"
  }

  private func applyProfile(_ p: Profile) {
    selectedProfile = p
    let s = profileSizes(p)
    cpu = s.cpu
    ram = s.ram
    disk = s.disk
  }

  private func profileTitle(_ p: Profile) -> String {
    switch p {
    case .auto: l10n.t("profile_auto")
    case .light: l10n.t("profile_light")
    case .balanced: l10n.t("profile_balanced")
    case .development: l10n.t("profile_developer")
    case .pro: l10n.t("profile_pro")
    }
  }

  private func refreshStatus() async {
    checkingStatus = true
    defer { checkingStatus = false }
    guard machine != nil else { installed = false; running = false; return }
    if let out = try? await Engine.run(["llm-status", vmName, provider.rawValue]) {
      let parts = out.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\t")
      if parts.count >= 2 {
        installed = parts[0] == "INSTALLED"
        running = parts[1] == "RUNNING"
      }
    }
  }

  /// Launches `ai-llm` using the exact same `store.launch(...)` & `ActivityPanel` flow as New Machine!
  private func launchLikeNewMachine() {
    let createArgs: [String]? = machine == nil
      ? [
        selectedOSID, String(cpu), String(ram), String(disk),
        "0", "0", "none", "default", "0", "auto", "0", "xfce",
        privateNetwork ? "private" : "internet",
      ]
      : nil
    store.launch(
      vmName,
      create: createArgs,
      llmProvider: provider.rawValue,
      llmModel: chosenModelID)
  }

  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          // Header with Gemini-style Spark Logo
          HStack(alignment: .center, spacing: 14) {
            ZStack {
              RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                  LinearGradient(
                    colors: [Color(hex: 0x1D2840), Color(hex: 0x0C1320)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(
                  RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(
                      LinearGradient(
                        colors: [Color(hex: 0x4FC3FF).opacity(0.65), Color(hex: 0xA855F7).opacity(0.45)],
                        startPoint: .topLeading, endPoint: .bottomTrailing),
                      lineWidth: 1.0))
              GeminiSparkLogo(size: 26)
            }
            .frame(width: 46, height: 46)

            VStack(alignment: .leading, spacing: 3) {
              Text(l10n.t("ai_llm_lab")).font(.system(size: 28, weight: .bold))
              Text("Dedicated ARM64 Linux VM with Ollama or vLLM preinstalled — launches just like New machine.")
                .font(.system(size: 13)).foregroundStyle(Color.muted)
            }
            Spacer()
            HStack(spacing: 7) {
              Circle()
                .fill(effectiveReady ? Color.green : (vmRunning ? Color.orange : Color.muted))
                .frame(width: 7.5, height: 7.5)
              Text(
                checkingStatus ? "Checking…"
                  : effectiveReady ? "\(provider.title) Ready"
                  : (vmRunning ? "Setup Needed" : (machine == nil ? "New VM" : "Stopped"))
              )
              .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
            }
            .padding(.horizontal, 12).padding(.vertical, 6).glass(999, 0.05)
          }

          // Existing VM quick status bar
          if let m = machine {
            HStack(spacing: 12) {
              DistroIcon(d: m.distro).scaleEffect(0.88).frame(width: 34, height: 34)
              VStack(alignment: .leading, spacing: 2) {
                Text("\(vmName) · \(m.distro.name) \(m.distro.version)")
                  .font(.system(size: 13.5, weight: .semibold))
                Text("\(m.cpu) vCPU · \(m.ram) GiB RAM · \(m.disk) GiB disk · \(m.running ? "Running" : "Stopped") · Terminal Only")
                  .font(.caption).foregroundStyle(Color.muted)
              }
              Spacer()
              if m.running {
                Button { store.stop(vmName) } label: { Label("Stop", systemImage: "stop.fill") }
                  .buttonStyle(QuietButton())
                Button { store.openTerminalOnly(vmName) } label: { Label("Open Terminal", systemImage: "apple.terminal.fill") }
                  .buttonStyle(QuietButton())
              }
            }
            .padding(13).glass(12, 0.04)
          }

          FlowStepper(
            steps: ["Provider & Model", "OS & Resources", "Review & Launch"],
            current: $step
          ) { _ in true }

          Group {
            if step == 0 {
              page1ProviderAndModels
                .transition(reduce ? .opacity : .opacity.combined(with: .offset(y: 6)))
            } else if step == 1 {
              page2OSAndResources
                .transition(reduce ? .opacity : .opacity.combined(with: .offset(y: 6)))
            } else {
              page3ReviewAndLaunch
                .transition(reduce ? .opacity : .opacity.combined(with: .offset(y: 6)))
            }
          }
          .animation(reduce ? nil : .easeInOut(duration: 0.22), value: step)
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 20)
        .frame(maxWidth: 1120)
        .frame(maxWidth: .infinity)
      }

      Divider()
      HStack(spacing: 12) {
        if step > 0 {
          Button {
            withAnimation(reduce ? nil : .easeInOut(duration: 0.2)) { step -= 1 }
          } label: {
            Label(l10n.t("back"), systemImage: "chevron.left")
          }
          .buttonStyle(QuietButton())
        }

        let mLabel = chosenModelID.isEmpty ? "Env only" : chosenModelID
        Text("\(provider.title)  ·  \(mLabel)  ·  \(selectedOS.name) \(selectedOS.version)  ·  \(cpu)c / \(ram)G / \(disk)G")
          .font(.system(size: 11.5, design: .monospaced))
          .foregroundStyle(Color.muted)
          .lineLimit(1)
        Spacer()

        if step == 0 {
          Button {
            withAnimation(reduce ? nil : .easeInOut(duration: 0.2)) {
              if selectedProfile == .auto { applyProfile(.auto) }
              step = 1
            }
          } label: {
            HStack(spacing: 6) { Text("Next: OS & Resources"); Image(systemName: "arrow.right") }
          }
          .buttonStyle(MainButton())
        } else if step == 1 {
          Button {
            withAnimation(reduce ? nil : .easeInOut(duration: 0.2)) { step = 2 }
          } label: {
            HStack(spacing: 6) { Text(l10n.t("next_review")); Image(systemName: "arrow.right") }
          }
          .buttonStyle(MainButton())
        } else {
          Button {
            launchLikeNewMachine()
          } label: {
            Label(
              machine == nil
                ? (chosenModelID.isEmpty ? "Launch \(provider.title) VM" : "Launch & Auto-Run LLM")
                : "Setup \(provider.title) & Open Terminal",
              systemImage: "play.fill")
          }
          .buttonStyle(MainButton())
          .disabled(store.busy != nil || store.refreshing)
        }
      }
      .padding(.horizontal, 28)
      .padding(.vertical, 14)
      .background(Color.black.opacity(0.45))
    }
    .onAppear { applyProfile(.auto) }
    .task(id: "\(provider.rawValue)-\(vmRunning)") {
      await refreshStatus()
    }
  }

  // MARK: - Page 1: Provider & Model Catalog (with actual model-family logos)
  private var page1ProviderAndModels: some View {
    VStack(alignment: .leading, spacing: 18) {
      VStack(alignment: .leading, spacing: 9) {
        Cap("Choose LLM Provider")
        HStack(spacing: 12) {
          ForEach(LLMProvider.allCases) { p in
            let active = provider == p
            Button {
              withAnimation(reduce ? nil : .easeOut(duration: 0.16)) {
                provider = p
                selectedCatalogID = LLMCatalogModel.catalog(for: p).first?.id
                modelCategory = "All"
                customModelTag = ""
                if selectedProfile == .auto { applyProfile(.auto) }
              }
              Task { await refreshStatus() }
            } label: {
              HStack(spacing: 12) {
                LLMProviderLogo(provider: p, size: 42, active: active)
                VStack(alignment: .leading, spacing: 3) {
                  Text(p.title).font(.system(size: 15, weight: .semibold))
                  Text(p == .ollama ? "Native ARM64 runtime · port 11434" : "OpenAI-compatible server · port 8000/v1")
                    .font(.system(size: 11)).foregroundStyle(Color.muted)
                }
                Spacer()
                Image(systemName: active ? "checkmark.circle.fill" : "circle")
                  .font(.system(size: 16))
                  .foregroundStyle(active ? Color.neon : .white.opacity(0.22))
              }
              .padding(14).frame(maxWidth: .infinity, alignment: .leading)
              .modifier(Highlight(active: active))
            }
          }
        }
      }

      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Cap("\(provider.title) Models (\(filteredCatalog.count))")
          Spacer()
          Button {
            selectedCatalogID = nil
            customModelTag = ""
          } label: {
            HStack(spacing: 6) {
              Image(systemName: chosenModelID.isEmpty ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 11.5))
                .foregroundStyle(chosenModelID.isEmpty ? Color.neon : Color.muted)
              Text("No model (Environment only)")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(chosenModelID.isEmpty ? Color.neon : .white.opacity(0.82))
            }
            .padding(.horizontal, 11).frame(height: 28)
            .glass(8, chosenModelID.isEmpty ? 0.08 : 0.04)
          }
        }

        HStack(spacing: 10) {
          HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(Color.muted)
            TextField("Search \(provider.title) models by name, B params, or size…", text: $modelSearch)
              .textFieldStyle(.plain).font(.system(size: 12.5))
            if !modelSearch.isEmpty {
              Button { modelSearch = "" } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 11.5)).foregroundStyle(Color.muted)
              }
            }
          }
          .padding(.horizontal, 11).frame(maxWidth: .infinity).frame(height: 36).glass(9, 0.045)

          HStack(spacing: 6) {
            Image(systemName: "tag.fill").font(.system(size: 11)).foregroundStyle(Color.muted)
            TextField(provider == .ollama ? "Custom tag…" : "Custom HF repo…", text: $customModelTag)
              .textFieldStyle(.plain).font(.system(size: 12, design: .monospaced))
              .onChange(of: customModelTag) { _, val in
                if !val.trimmingCharacters(in: .whitespaces).isEmpty { selectedCatalogID = nil }
              }
          }
          .padding(.horizontal, 10).frame(width: 195, height: 36).glass(9, 0.045)

          Menu {
            ForEach(LLMSortOption.allCases) { opt in
              Button {
                withAnimation(reduce ? nil : .easeOut(duration: 0.16)) { modelSort = opt }
              } label: {
                if modelSort == opt {
                  Label(opt.rawValue, systemImage: "checkmark")
                } else {
                  Text(opt.rawValue)
                }
              }
            }
          } label: {
            HStack(spacing: 6) {
              Image(systemName: "arrow.up.arrow.down")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.neon)
              Text(modelSort.rawValue)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)
              Image(systemName: "chevron.down")
                .font(.system(size: 9))
                .foregroundStyle(Color.muted)
            }
            .padding(.horizontal, 11).frame(height: 36).glass(9, 0.05)
          }
          .help("Sort models by size, B parameters, or latest release")
        }

        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 6) {
            ForEach(modelCategories, id: \.self) { cat in
              let active = modelCategory == cat
              Button { modelCategory = cat } label: {
                Text(cat)
                  .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                  .foregroundStyle(active ? Color.ink : Color.muted)
                  .padding(.horizontal, 12).frame(height: 27)
                  .background(active ? Color.neon : Color.white.opacity(0.05), in: Capsule())
              }
            }
          }
        }

        LazyVGrid(
          columns: [GridItem(.adaptive(minimum: 270, maximum: 420), spacing: 11)],
          spacing: 11
        ) {
          ForEach(filteredCatalog) { m in
            let active = customModelTag.trimmingCharacters(in: .whitespaces).isEmpty && selectedCatalogID == m.id
            let fitsHost = m.minRAMGiB <= Profile.hostRAMGiB
            Button {
              withAnimation(reduce ? nil : .easeOut(duration: 0.14)) {
                customModelTag = ""
                selectedCatalogID = m.id
                if selectedProfile == .auto { applyProfile(.auto) }
              }
            } label: {
              HStack(alignment: .center, spacing: 12) {
                ModelFamilyLogo(modelID: m.id, size: 38)
                VStack(alignment: .leading, spacing: 4) {
                  HStack(spacing: 6) {
                    Text(m.name).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                    Text(m.params)
                      .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                      .foregroundStyle(Color.ink)
                      .padding(.horizontal, 5).padding(.vertical, 1.5)
                      .background(active ? Color.neon : Color.white.opacity(0.82), in: RoundedRectangle(cornerRadius: 4))
                    Spacer(minLength: 2)
                    Text(m.sizeLabel)
                      .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                      .foregroundStyle(active ? Color.neon : Color.muted)
                  }
                  Text(m.summary).font(.system(size: 11)).foregroundStyle(Color.muted).lineLimit(1)
                  HStack(spacing: 6) {
                    Text(m.category.uppercased())
                      .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                      .foregroundStyle(.white.opacity(0.6))
                    Spacer()
                    Text(fitsHost ? "≥\(m.minRAMGiB)G RAM" : "Heavy · \(m.minRAMGiB)G+")
                      .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                      .foregroundStyle(fitsHost ? Color.green.opacity(0.92) : Color.orange)
                  }
                }
              }
              .padding(12)
              .frame(maxWidth: .infinity, alignment: .leading)
              .modifier(Highlight(active: active))
            }
          }
        }
      }
      .padding(18)
      .glass(16, 0.045)
    }
  }

  // MARK: - Page 2: Curated OS & Resources
  private var page2OSAndResources: some View {
    VStack(alignment: .leading, spacing: 18) {
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Cap("LLM-Compatible ARM64 Linux OS")
          Spacer()
          Text("Debian 13 recommended · 324 MB lightweight shared lab OS")
            .font(.system(size: 11, design: .monospaced)).foregroundStyle(Color.muted)
        }
        LazyVGrid(
          columns: [GridItem(.adaptive(minimum: 220, maximum: 360), spacing: 10)],
          spacing: 10
        ) {
          ForEach(llmCompatibleOS) { os in
            let active = selectedOSID == os.id
            let isRecommended = os.id == "debian-13"
            Button {
              withAnimation(reduce ? nil : .easeOut(duration: 0.14)) { selectedOSID = os.id }
            } label: {
              HStack(spacing: 12) {
                DistroIcon(d: os).frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 2) {
                  HStack(spacing: 6) {
                    Text(os.name).font(.system(size: 13.5, weight: .semibold))
                    if isRecommended {
                      Text("RECOMMENDED")
                        .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal, 5).padding(.vertical, 1.5)
                        .background(Color.neon, in: RoundedRectangle(cornerRadius: 4))
                    }
                  }
                  Text(isRecommended ? "\(os.version) · Shared lab image" : os.version)
                    .font(.system(size: 11)).foregroundStyle(Color.muted).lineLimit(1)
                }
                Spacer()
                Image(systemName: active ? "checkmark.circle.fill" : "circle")
                  .foregroundStyle(active ? Color.neon : .white.opacity(0.22))
              }
              .padding(12).frame(maxWidth: .infinity, alignment: .leading)
              .modifier(Highlight(active: active))
            }
          }
        }
      }

      Divider()

      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Cap("Compute Resources")
          Spacer()
          HStack(spacing: 2) {
            ForEach(Profile.allCases, id: \.rawValue) { p in
              let s = profileSizes(p)
              let active = selectedProfile == p && (cpu, ram, disk) == (s.cpu, s.ram, s.disk)
              Button {
                withAnimation(reduce ? nil : .easeOut(duration: 0.16)) { applyProfile(p) }
              } label: {
                HStack(spacing: 4) {
                  if p == .auto { Image(systemName: "wand.and.stars").font(.system(size: 10)) }
                  Text(profileTitle(p)).font(.system(size: 11.5, weight: active ? .semibold : .medium))
                }
                .padding(.horizontal, 10).frame(height: 25)
                .foregroundStyle(active ? Color.neon : Color.muted)
                .background(active ? Color.neon.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
              }
            }
          }
          .padding(3).glass(9, 0.04)
        }

        HStack(spacing: 12) {
          LLMResourceCard(name: l10n.t("cpu"), icon: "cpu", unit: cpu == 1 ? "core" : "cores", value: $cpu, range: 1...maxCPU, step: 1)
          LLMResourceCard(name: l10n.t("memory"), icon: "memorychip", unit: "GiB", value: $ram, range: 2...maxRAM, step: 1)
          LLMResourceCard(name: l10n.t("disk_limit"), icon: "internaldrive", unit: "GiB", value: $disk, range: 16...512, step: 8)
        }

        if selectedProfile == .auto {
          HStack(spacing: 6) {
            Image(systemName: "wand.and.stars").font(.system(size: 11)).foregroundStyle(Color.neon)
            Text(autoSummary).font(.caption).foregroundStyle(Color.muted)
          }
        }
      }

      Divider()

      HStack(spacing: 12) {
        Cap(l10n.t("network_access"))
        Spacer()
        Button { privateNetwork = false } label: {
          HStack(spacing: 7) {
            Image(systemName: "globe").foregroundStyle(!privateNetwork ? Color.neon : Color.muted)
            Text(l10n.t("internet_nat")).font(.system(size: 12.5, weight: .semibold))
          }
          .padding(.horizontal, 14).frame(height: 36).modifier(Highlight(active: !privateNetwork))
        }
        Button { privateNetwork = true } label: {
          HStack(spacing: 7) {
            Image(systemName: "lock.shield.fill").foregroundStyle(privateNetwork ? Color.neon : Color.muted)
            Text(l10n.t("private_offline")).font(.system(size: 12.5, weight: .semibold))
          }
          .padding(.horizontal, 14).frame(height: 36).modifier(Highlight(active: privateNetwork))
        }
      }
    }
    .padding(20)
    .glass(16, 0.045)
  }

  // MARK: - Page 3: Review & Launch (Uses standard ActivityPanel just like New Machine)
  private var page3ReviewAndLaunch: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack(spacing: 14) {
        LLMProviderLogo(provider: provider, size: 46, active: true)
        VStack(alignment: .leading, spacing: 3) {
          Cap(l10n.t("ready_to_launch"))
          Text("\(vmName) · \(provider.title) on \(selectedOS.name) \(selectedOS.version)")
            .font(.system(size: 20, weight: .bold))
        }
        Spacer()
        Button("Edit Model") { step = 0 }.buttonStyle(QuietButton())
        Button("Edit OS") { step = 1 }.buttonStyle(QuietButton())
      }

      LazyVGrid(
        columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
        spacing: 12
      ) {
        reviewTile("LLM Provider", "sparkles", "\(provider.title) (\(provider.endpoint))")
        reviewTile("Selected Model", "cube.fill", chosenModelID.isEmpty ? "Environment only (no pull)" : chosenModelID)
        reviewTile("Operating System", "desktopcomputer", "\(selectedOS.name) \(selectedOS.version)")
        reviewTile("Compute Allocation", "cpu", "\(cpu) vCPU · \(ram) GiB RAM · \(disk) GiB disk")
        reviewTile("Network Access", "globe", privateNetwork ? l10n.t("private_offline") : l10n.t("internet_nat"))
        reviewTile("Access Mode", "apple.terminal.fill", chosenModelID.isEmpty ? "Terminal Only (CLI)" : "Auto-run in Terminal")
      }

      Text(
        "Clicking Launch uses MAC-SL’s standard setup screen with live logs, cancel/background support, and automatic \(provider.title) installation."
      )
      .font(.caption)
      .foregroundStyle(Color.muted)
    }
    .padding(22)
    .glass(16, 0.045)
  }

  private func reviewTile(_ label: String, _ icon: String, _ value: String) -> some View {
    HStack(spacing: 12) {
      Image(systemName: icon)
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(Color.neon)
        .frame(width: 34, height: 34)
        .glass(9, 0.05)
      VStack(alignment: .leading, spacing: 2) {
        Text(label.uppercased()).font(.system(size: 9.5, weight: .bold, design: .monospaced)).foregroundStyle(Color.muted)
        Text(value).font(.system(size: 13, weight: .semibold)).lineLimit(1)
      }
      Spacer(minLength: 0)
    }
    .padding(13).glass(12, 0.035)
  }
}

private struct LLMResourceCard: View {
  let name: String; let icon: String; let unit: String
  @Binding var value: Int; let range: ClosedRange<Int>; let step: Int

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Label(name, systemImage: icon).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.muted)
        Spacer()
        Text("max \(range.upperBound)").font(.system(size: 10, design: .monospaced)).foregroundStyle(Color.muted.opacity(0.75))
      }
      HStack {
        Text("\(value) \(unit)").font(.system(size: 16, weight: .bold)).monospacedDigit()
        Spacer()
        Stepper(name, value: $value, in: range, step: step).labelsHidden()
      }
    }
    .padding(13).frame(maxWidth: .infinity).glass(12, 0.045)
  }
}

struct LocalLLMShell: View {
  let title: String
  @ObservedObject var tab: Session
  @ObservedObject var store: Workspace

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        GeminiSparkLogo(size: 16)
        Text(title).font(.system(size: 13.5, weight: .semibold))
        Spacer()
        Button { tab.connect() } label: { Label("Restart", systemImage: "arrow.clockwise").font(.system(size: 11.5)) }.buttonStyle(QuietButton())
        Button { store.close(tab) } label: { Label("Close", systemImage: "xmark").font(.system(size: 11.5)) }.buttonStyle(QuietButton())
      }
      .padding(.horizontal, 16).padding(.vertical, 10).background(Color.black.opacity(0.35))
      Divider()
      TerminalPane(session: tab).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }
}

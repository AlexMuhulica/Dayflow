//
//  LocalPIIScorer.swift
//  Dayflow
//
//  Local, offline PII & secret detector that plugs into Dayflow's existing
//  PrivacyShieldFrameMasker + PIIMaskRules + PrivacyShieldPixelator pipeline.
//  Combines checksum validation (Luhn credit cards, ISO 13616 Mod-97 IBANs),
//  known token/credential patterns (JWTs, Bearer/Basic headers, URL passwords,
//  API key prefixes), Shannon entropy scoring, and spatial OCR label context
//  from `PIIEncoder.context(for:index:)` (English + German).
//

import Foundation

/// Shared scoring interface satisfied by both the Core ML `PIIModelRunner` and `LocalPIIScorer`.
protocol PIIScoring: Sendable {
  func scores(lines: [PIIOCRLine], page: PIIEncoder.Page) throws -> (
    sensitive: [[Float]], best: [[Int]]
  )
}

extension PIIModelRunner: PIIScoring {}

final class LocalPIIScorer: PIIScoring, @unchecked Sendable {
  // MARK: - Compiled patterns

  /// Candidate credit card runs: 13–19 digits with optional single spaces or dashes.
  private static let cardCandidate = PIIRegex(
    #"(?<![0-9A-Za-z])(?:\d[ -]?){12,18}\d(?![0-9A-Za-z])"#)

  /// Candidate IBANs: 2-letter country code + 2 check digits + 11–30 alphanumerics (with optional spaces).
  private static let ibanCandidate = PIIRegex(
    #"(?<![A-Za-z0-9])[A-Z]{2}\d{2}(?:[ ]?[A-Z0-9]{2,4}){3,8}(?![A-Za-z0-9])"#)

  /// JWTs: header.payload.signature starting with `eyJ`.
  private static let jwtPattern = PIIRegex(
    #"(?<![A-Za-z0-9_-])eyJ[A-Za-z0-9_-]{8,}\.eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}(?![A-Za-z0-9_-])"#
  )

  /// Authorization: Bearer / Basic header values.
  private static let authHeaderPattern = PIIRegex(
    #"\b(?:Bearer|Basic)\s+(?<value>[A-Za-z0-9._~+/=-]{12,})"#,
    caseInsensitive: true,
    groupNames: ["value"]
  )

  /// Embedded password in a connection URL (`postgres://user:PASS@host`).
  private static let urlPasswordPattern = PIIRegex(
    #"\b(?:postgres(?:ql)?|mysql|mariadb|mongodb(?:\+srv)?|rediss?|amqps?|ftps?|https?|sftp)://[^:\s/@]+:(?<value>[^@\s/]{3,})@"#,
    caseInsensitive: true,
    groupNames: ["value"]
  )

  /// Extra high-confidence API key / token prefixes beyond `PIIMaskRules.maskKeyPrefixes`.
  private static let extraKeyPrefixPattern = PIIRegex(
    #"(?<![A-Za-z0-9_-])(?:AIza[0-9A-Za-z_-]{30,}|sk-[A-Za-z0-9_-]{20,}|sk_(?:live|test)_[0-9A-Za-z]{16,}|rk_(?:live|test)_[0-9A-Za-z]{16,}|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{30,}|glpat-[A-Za-z0-9_-]{16,}|xox[baprs]-[A-Za-z0-9-]{16,}|A(?:KIA|SIA)[0-9A-Z]{16}|SG\.[A-Za-z0-9_-]{16,}\.[A-Za-z0-9_-]{16,}|hf_[A-Za-z0-9]{20,}|whsec_[A-Za-z0-9]{20,}|shpat_[a-fA-F0-9]{24,}|npm_[A-Za-z0-9]{20,}|pypi-[A-Za-z0-9_-]{24,})(?![A-Za-z0-9_-])"#
  )

  /// US Social Security Number (`123-45-6789`).
  private static let usSSNPattern = PIIRegex(#"(?<!\d)\d{3}-\d{2}-\d{4}(?!\d)"#)

  /// Inline `Label: value` or `Label = value` splits.
  private static let inlineKeyValue = PIIRegex(
    #"^\s*(?<label>[A-Za-zÄÖÜäöüß0-9_./ -]{2,42}?)\s*(?::|=)\s*(?<value>.+?)\s*$"#,
    groupNames: ["label", "value"]
  )

  /// Inline secret assignment inside code / `.env` / JSON (`"api_key": "..."`, `SECRET=...`).
  private static let envOrJSONSecret = PIIRegex(
    #"['"]?(?<label>[A-Za-z0-9_.-]*(?:secret|token|api[_-]?key|access[_-]?key|private[_-]?key|signing[_-]?key|auth[_-]?key|client[_-]?secret|webhook[_-]?secret|password|passwort|passwd|kennwort|pwd)[A-Za-z0-9_.-]*)['"]?\s*[:=]\s*['"]?(?<value>[^\s'",;)}\]]{6,})['"]?"#,
    caseInsensitive: true,
    groupNames: ["label", "value"]
  )

  /// Non-whitespace tokens for entropy / contextual scans.
  private static let tokenPattern = PIIRegex(#"[^\s"'(),<>\[\]{}=;|]+"#)

  // MARK: - Context label matchers (English + German)

  private static let passwordLabelRegex = PIIRegex(
    #"\b(?:pass(?:word|wort|phrase|code)|kennwort|passwd|pwd|pin(?:-?code)?|wlan[- ]?(?:passwort|schl[uü]ssel)|wi-?fi[- ]?(?:password|key)|master[- ]?pass(?:word|wort)|wiederherstellungs(?:schl[uü]ssel|code))\b"#,
    caseInsensitive: true
  )

  private static let secretLabelRegex = PIIRegex(
    #"\b(?:api[- _]?key|secret(?:[- _]?key)?|access[- _]?key|private[- _]?key|auth[- _]?token|access[- _]?token|refresh[- _]?token|bearer[- _]?token|client[- _]?secret|signing[- _]?secret|webhook[- _]?secret|token|schl[uü]ssel|geheimnis)\b"#,
    caseInsensitive: true
  )

  private static let cardContextRegex = PIIRegex(
    #"\b(?:cvv|cvc|csc|cvv2|security[- ]?code|pr[uü]fziffer|sicherheitscode|card[- ]?number|kartennummer|kreditkarte|credit[- ]?card|expir(?:y|ation)|g[uü]ltig[- ]?bis|ablaufdatum)\b"#,
    caseInsensitive: true
  )

  private static let bankContextRegex = PIIRegex(
    #"\b(?:iban|bic|swift|kontonummer|account[- ]?(?:no|num|number|#)|routing[- ]?(?:no|num|number)|blz|bankleitzahl|sort[- ]?code)\b"#,
    caseInsensitive: true
  )

  private static let govIDContextRegex = PIIRegex(
    #"\b(?:ssn|social[- ]?security|steuer-?id|steuernummer|tax[- ]?id|tin|personalausweis|ausweisnummer|reisepass|passport|id[- ]?number|f[uü]hrerschein|driver'?s?[- ]?licen[cs]e|sozialversicherung|versichertennummer)\b"#,
    caseInsensitive: true
  )

  private static let expiryPattern = PIIRegex(#"(?<!\d)(?:0[1-9]|1[0-2])\s*/\s*(?:\d{2}|\d{4})(?!\d)"#)
  private static let cvvPattern = PIIRegex(#"(?<!\d)\d{3,4}(?!\d)"#)
  private static let bankAccountValuePattern = PIIRegex(
    #"(?<![A-Za-z0-9])(?:[A-Z]{6}[A-Z0-9]{2}(?:[A-Z0-9]{3})?|\d[\d -]{5,20}\d)(?![A-Za-z0-9])"#)
  private static let govIDValuePattern = PIIRegex(
    #"(?<![A-Za-z0-9])[A-Z0-9][A-Z0-9 -]{5,19}[A-Z0-9](?![A-Za-z0-9])"#)

  private static let hexOrUUIDPattern = PIIRegex(
    #"^(?:[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}|[0-9a-fA-F]{7,40})$"#
  )

  /// Common UI placeholder words that appear near Password/API Key labels and should NOT be masked.
  private static let placeholderWords: Set<String> = [
    "password", "passwort", "kennwort", "enter", "eingeben", "required", "erforderlich",
    "forgot", "vergessen", "reset", "zurücksetzen", "change", "ändern", "show", "hide",
    "anzeigen", "verbergen", "ausblenden", "copy", "kopieren", "copied", "kopiert",
    "none", "empty", "leer", "optional", "confirm", "bestätigen", "repeat", "wiederholen",
    "new", "neu", "current", "aktuell", "old", "alt", "save", "speichern", "cancel", "abbrechen",
    "submit", "login", "anmelden", "sign", "continue", "weiter", "create", "erstellen",
    "generate", "generieren", "regenerate", "revoke", "widerrufen", "delete", "löschen",
    "edit", "bearbeiten", "add", "hinzufügen", "default", "standard", "example", "beispiel",
    "placeholder", "your", "dein", "deine", "ihr", "ihre", "null", "nil", "true", "false",
    "undefined", "not set", "nicht festgelegt",
  ]

  // MARK: - PIIScoring

  func scores(lines: [PIIOCRLine], page: PIIEncoder.Page) throws -> (
    sensitive: [[Float]], best: [[Int]]
  ) {
    var sensitive = lines.map { [Float](repeating: 0, count: $0.text.unicodeScalars.count) }
    var best = lines.map { [Int](repeating: 0, count: $0.text.unicodeScalars.count) }

    func mark(_ lineIndex: Int, _ range: Range<Int>, label: Int, score: Float = 0.95) {
      let limit = sensitive[lineIndex].count
      let lo = max(0, min(range.lowerBound, limit))
      let hi = max(lo, min(range.upperBound, limit))
      for i in lo..<hi {
        if score > sensitive[lineIndex][i] {
          sensitive[lineIndex][i] = score
          best[lineIndex][i] = label
        }
      }
    }

    for (index, ocrLine) in lines.enumerated() {
      let text = PIILineText(ocrLine.text)
      guard text.count > 0 else { continue }

      // Spatial context from the nearest label directly above or to the left.
      let spatialContext = PIIEncoder.context(for: lines, index: index)

      // 1. High-precision format + checksum detectors (work anywhere without needing a label).
      for match in Self.cardCandidate.matches(in: text) {
        let raw = text.slice(match.start, match.end)
        if Self.isValidCreditCard(raw) {
          mark(index, match.range, label: PIILabel.card, score: 0.99)
        }
      }

      for match in Self.ibanCandidate.matches(in: text) {
        let raw = text.slice(match.start, match.end)
        if Self.isValidIBAN(raw) {
          mark(index, match.range, label: PIILabel.bank, score: 0.99)
        }
      }

      for match in Self.jwtPattern.matches(in: text) {
        mark(index, match.range, label: PIILabel.secret, score: 0.98)
      }

      for match in Self.extraKeyPrefixPattern.matches(in: text) {
        mark(index, match.range, label: PIILabel.secret, score: 0.98)
      }

      for match in Self.authHeaderPattern.matches(in: text) {
        if let value = match.groups["value"] {
          mark(index, value, label: PIILabel.secret, score: 0.96)
        }
      }

      for match in Self.urlPasswordPattern.matches(in: text) {
        if let value = match.groups["value"] {
          let raw = text.slice(value.lowerBound, value.upperBound)
          if !Self.isPlaceholder(raw) {
            mark(index, value, label: PIILabel.password, score: 0.97)
          }
        }
      }

      for match in Self.usSSNPattern.matches(in: text) {
        let raw = text.slice(match.start, match.end)
        if Self.isValidUSSSN(raw) {
          mark(index, match.range, label: PIILabel.govID, score: 0.95)
        }
      }

      // 2. Inline code / `.env` / JSON secret assignments (e.g. `API_KEY="abc..."`, `password=xyz`).
      for match in Self.envOrJSONSecret.matches(in: text) {
        guard let labelRange = match.groups["label"], let valueRange = match.groups["value"] else {
          continue
        }
        let labelStr = text.slice(labelRange.lowerBound, labelRange.upperBound)
        let valueStr = text.slice(valueRange.lowerBound, valueRange.upperBound)
        guard !Self.isPlaceholder(valueStr), !Self.looksLikeEnvReference(valueStr) else {
          continue
        }
        let isPass = Self.passwordLabelRegex.search(labelStr)
        if isPass || Self.looksLikeSecretValue(valueStr) {
          mark(index, valueRange, label: isPass ? PIILabel.password : PIILabel.secret, score: 0.94)
        }
      }

      // 3. Inline `Label: value` (forms, settings, dialogs, German & English).
      if let kv = Self.inlineKeyValue.matchAtStart(of: text),
        let labelRange = kv.groups["label"], let valueRange = kv.groups["value"]
      {
        let labelStr = text.slice(labelRange.lowerBound, labelRange.upperBound)
        let valueStr = text.slice(valueRange.lowerBound, valueRange.upperBound)
        if !Self.isPlaceholder(valueStr) {
          if Self.passwordLabelRegex.search(labelStr) {
            if Self.looksLikePasswordOrPINValue(valueStr, label: labelStr) {
              mark(index, valueRange, label: PIILabel.password, score: 0.93)
            }
          } else if Self.secretLabelRegex.search(labelStr) {
            if Self.looksLikeSecretValue(valueStr) {
              mark(index, valueRange, label: PIILabel.secret, score: 0.93)
            }
          } else if Self.cardContextRegex.search(labelStr) {
            if Self.cvvPattern.search(valueStr) || Self.expiryPattern.search(valueStr) {
              mark(index, valueRange, label: PIILabel.card, score: 0.92)
            }
          } else if Self.bankContextRegex.search(labelStr) {
            if Self.bankAccountValuePattern.search(valueStr) {
              mark(index, valueRange, label: PIILabel.bank, score: 0.92)
            }
          } else if Self.govIDContextRegex.search(labelStr) {
            if valueStr.unicodeScalars.contains(where: PIIPython.isDigit)
              && Self.govIDValuePattern.search(valueStr)
            {
              mark(index, valueRange, label: PIILabel.govID, score: 0.92)
            }
          }
        }
      }

      // 4. Spatial label context (value sits directly below or right of a sensitive field label).
      if !spatialContext.isEmpty {
        let trimmed = PIIPython.strip(text.string)
        if !Self.isPlaceholder(trimmed) {
          if Self.passwordLabelRegex.search(spatialContext) {
            if Self.looksLikePasswordOrPINValue(trimmed, label: spatialContext),
              !Self.passwordLabelRegex.search(trimmed)
            {
              mark(index, 0..<text.count, label: PIILabel.password, score: 0.9)
            }
          } else if Self.secretLabelRegex.search(spatialContext) {
            for token in Self.tokenPattern.matches(in: text) {
              let value = text.slice(token.start, token.end)
              if !Self.isPlaceholder(value), Self.looksLikeSecretValue(value) {
                mark(index, token.range, label: PIILabel.secret, score: 0.9)
              }
            }
          } else if Self.cardContextRegex.search(spatialContext) {
            for match in Self.expiryPattern.matches(in: text) {
              mark(index, match.range, label: PIILabel.card, score: 0.9)
            }
            if Self.cvvPattern.fullMatch(trimmed) {
              mark(index, 0..<text.count, label: PIILabel.card, score: 0.9)
            }
          } else if Self.bankContextRegex.search(spatialContext) {
            for match in Self.bankAccountValuePattern.matches(in: text) {
              let val = text.slice(match.start, match.end)
              if val.unicodeScalars.contains(where: PIIPython.isDigit)
                || Self.bankContextRegex.search(spatialContext)
              {
                mark(index, match.range, label: PIILabel.bank, score: 0.9)
              }
            }
          } else if Self.govIDContextRegex.search(spatialContext) {
            for match in Self.govIDValuePattern.matches(in: text) {
              let val = text.slice(match.start, match.end)
              if val.unicodeScalars.contains(where: PIIPython.isDigit) {
                mark(index, match.range, label: PIILabel.govID, score: 0.9)
              }
            }
          }
        }
      }
    }

    return (sensitive, best)
  }

  // MARK: - Checksum & Heuristic Validators

  /// Validates a candidate card number (13–19 digits, valid IIN prefix, Luhn checksum == 0).
  static func isValidCreditCard(_ raw: String) -> Bool {
    let digits = raw.unicodeScalars.compactMap { scalar -> Int? in
      guard scalar.value >= 48 && scalar.value <= 57 else { return nil }
      return Int(scalar.value - 48)
    }
    guard (13...19).contains(digits.count) else { return false }
    // Reject all-same-digit sequences (e.g. 0000 0000 0000 0000).
    guard Set(digits).count > 1 else { return false }
    // Common card network leading digits: Visa (4), Mastercard (5/2), Amex (3), Discover (6).
    guard let first = digits.first, [2, 3, 4, 5, 6].contains(first) else { return false }

    var sum = 0
    for (idx, digit) in digits.reversed().enumerated() {
      if idx % 2 == 1 {
        let doubled = digit * 2
        sum += doubled > 9 ? doubled - 9 : doubled
      } else {
        sum += digit
      }
    }
    return sum % 10 == 0
  }

  /// Validates an IBAN using ISO 13616 length bounds and Mod-97 checksum (`remainder == 1`).
  static func isValidIBAN(_ raw: String) -> Bool {
    let compact = raw.unicodeScalars.filter { $0 != " " }.map(Character.init)
    guard (15...34).contains(compact.count) else { return false }
    // First 2 chars must be uppercase ASCII letters, next 2 ASCII digits.
    let chars = Array(compact)
    guard chars[0].isASCII && chars[0].isUppercase,
      chars[1].isASCII && chars[1].isUppercase,
      chars[2].isASCII && chars[2].isNumber,
      chars[3].isASCII && chars[3].isNumber
    else { return false }

    // Country-specific exact length check for common European IBANs to prevent false positives.
    let country = String(chars[0...1])
    let knownLengths: [String: Int] = [
      "DE": 22, "AT": 20, "CH": 21, "FR": 27, "GB": 22, "NL": 18, "ES": 24,
      "IT": 27, "BE": 16, "PL": 28, "SE": 24, "DK": 18, "NO": 15, "FI": 18,
      "IE": 22, "PT": 25, "LU": 20, "CZ": 24,
    ]
    if let expected = knownLengths[country], chars.count != expected {
      return false
    }

    // Move first 4 characters to the end and compute Mod-97 iteratively.
    let rearranged = Array(chars[4...]) + Array(chars[0..<4])
    var remainder = 0
    for ch in rearranged {
      guard let ascii = ch.asciiValue else { return false }
      if ascii >= 48 && ascii <= 57 {
        remainder = (remainder * 10 + Int(ascii - 48)) % 97
      } else if ascii >= 65 && ascii <= 90 {
        let val = Int(ascii - 55)  // A=10 ... Z=35
        remainder = (remainder * 10 + val / 10) % 97
        remainder = (remainder * 10 + val % 10) % 97
      } else {
        return false
      }
    }
    return remainder == 1
  }

  /// Validates US SSN structural rules (area != 000, 666, 900–999; group != 00; serial != 0000).
  static func isValidUSSSN(_ raw: String) -> Bool {
    let parts = raw.split(separator: "-")
    guard parts.count == 3,
      let area = Int(parts[0]), let group = Int(parts[1]), let serial = Int(parts[2])
    else { return false }
    return area != 0 && area != 666 && area < 900 && group != 0 && serial != 0
  }

  /// Shannon entropy in bits per character.
  static func shannonEntropy(of string: String) -> Double {
    guard !string.isEmpty else { return 0 }
    var counts: [Unicode.Scalar: Int] = [:]
    var total = 0
    for scalar in string.unicodeScalars {
      counts[scalar, default: 0] += 1
      total += 1
    }
    let length = Double(total)
    var entropy = 0.0
    for count in counts.values {
      let p = Double(count) / length
      entropy -= p * log2(p)
    }
    return entropy
  }

  private static func looksLikeSecretValue(_ value: String) -> Bool {
    let cleaned = PIIPython.strip(value, ".,;:)\"'`")
    guard cleaned.count >= 10 else { return false }
    if cleaned.hasPrefix("http://") || cleaned.hasPrefix("https://") || cleaned.hasPrefix("/") {
      return false
    }
    // Reject obvious placeholder runs (`xxxxxxxx`, `********`, `your_api_key`).
    if Set(cleaned.lowercased()).count <= 3 { return false }
    if cleaned.lowercased().contains("your_") || cleaned.lowercased().contains("example") {
      return false
    }
    // High-entropy strings or mixed character classes with sufficient length.
    let entropy = shannonEntropy(of: cleaned)
    if cleaned.count >= 16 && entropy >= 3.3 {
      return true
    }
    let scalars = cleaned.unicodeScalars
    let hasLetter = scalars.contains(where: PIIPython.isAlpha)
    let hasDigit = scalars.contains(where: PIIPython.isDigit)
    if hasLetter && hasDigit && cleaned.count >= 12 && entropy >= 2.8 {
      return true
    }
    // Allow 32+ char hex secrets when explicitly next to a secret label (skip short 7-char git SHAs).
    if cleaned.count >= 32 && hexOrUUIDPattern.fullMatch(cleaned) && !cleaned.contains("-") {
      return true
    }
    return false
  }

  private static func looksLikePasswordOrPINValue(_ value: String, label: String) -> Bool {
    let cleaned = PIIPython.strip(value)
    guard !cleaned.isEmpty else { return false }
    // Already masked dots/stars don't need pixelation.
    if cleaned.unicodeScalars.allSatisfy({ "•*·.".unicodeScalars.contains($0) }) {
      return false
    }
    let lowerLabel = label.lowercased()
    if lowerLabel.contains("pin") {
      return cleaned.count >= 4 && cleaned.count <= 12
        && cleaned.unicodeScalars.contains(where: PIIPython.isDigit)
    }
    // Ordinary passwords: at least 4 non-space chars and not a multi-word UI sentence.
    let words = PIIPython.split(cleaned)
    guard cleaned.count >= 4 && cleaned.count <= 64 && words.count <= 3 else { return false }
    // A single plain capitalized dictionary-looking word without digits/symbols is risky unless <= 1 word with mixed case/symbols/digits.
    if words.count > 1 {
      // Multi-word passphrase is OK only if it doesn't look like UI helper text.
      let lowerWords = words.map { $0.lowercased() }
      if lowerWords.contains(where: { placeholderWords.contains($0) }) { return false }
    }
    return true
  }

  private static func looksLikeEnvReference(_ value: String) -> Bool {
    value.hasPrefix("$") || value.hasPrefix("process.env") || value.hasPrefix("os.environ")
      || (value.hasPrefix("{{") && value.hasSuffix("}}"))
  }

  private static func isPlaceholder(_ value: String) -> Bool {
    let cleaned = PIIPython.strip(value, ".,;:!?\"'()[]*•·").lowercased()
    if cleaned.isEmpty { return true }
    if placeholderWords.contains(cleaned) { return true }
    if cleaned.hasPrefix("<") && cleaned.hasSuffix(">") { return true }
    if cleaned.hasPrefix("enter ") || cleaned.hasPrefix("type ") || cleaned.hasPrefix("paste ") {
      return true
    }
    return false
  }
}

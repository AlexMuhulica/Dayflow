import CoreGraphics
import XCTest

@testable import Dayflow

final class LocalPrivacyShieldTests: XCTestCase {
  private let scorer = LocalPIIScorer()
  private let rules = PIIMaskRules(threshold: 0.5, bip39Words: [])

  private func maskedSubstrings(for lines: [PIIOCRLine]) throws -> [[String]] {
    let page = PIIEncoder.page(lines)
    let scores = try scorer.scores(lines: lines, page: page)
    let preds = rules.apply(lines: lines, sensitive: scores.sensitive, best: scores.best)

    return zip(lines, preds).map { line, pred in
      let text = PIILineText(line.text)
      var result: [String] = []
      var i = 0
      while i < pred.count {
        guard PIILabel.masked.contains(pred[i]) else {
          i += 1
          continue
        }
        var j = i
        while j < pred.count && PIILabel.masked.contains(pred[j]) { j += 1 }
        result.append(text.slice(i, j))
        i = j
      }
      return result
    }
  }

  func testCreditCardLuhnAndInvalidNumberFiltering() throws {
    let lines = [
      PIIOCRLine(text: "Card: 4532 0151 1283 0366", box: CGRect(x: 20, y: 20, width: 300, height: 18)),
      PIIOCRLine(text: "Order: 4532 0151 1283 0367", box: CGRect(x: 20, y: 50, width: 300, height: 18)),
    ]
    let masked = try maskedSubstrings(for: lines)
    XCTAssertEqual(masked[0], ["4532 0151 1283 0366"])
    XCTAssertTrue(masked[1].isEmpty, "Invalid Luhn number must not be masked")
  }

  func testIBANMod97Validation() throws {
    let lines = [
      PIIOCRLine(
        text: "IBAN: DE89 3704 0044 0532 0130 00",
        box: CGRect(x: 20, y: 20, width: 350, height: 18)),
      PIIOCRLine(
        text: "Ref: DE00 3704 0044 0532 0130 00",
        box: CGRect(x: 20, y: 50, width: 350, height: 18)),
    ]
    let masked = try maskedSubstrings(for: lines)
    XCTAssertEqual(masked[0], ["DE89 3704 0044 0532 0130 00"])
    XCTAssertTrue(masked[1].isEmpty, "Invalid IBAN checksum must not be masked")
  }

  func testSecretsJWTBearerAndURLPasswords() throws {
    let jwt =
      "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U"
    let lines = [
      PIIOCRLine(text: "Authorization: Bearer \(jwt)", box: CGRect(x: 20, y: 20, width: 600, height: 18)),
      PIIOCRLine(
        text: "DATABASE_URL=postgres://admin:S3cr3tPass99@db.internal:5432/prod",
        box: CGRect(x: 20, y: 50, width: 600, height: 18)),
      PIIOCRLine(
        text: "GEMINI_KEY=AIzaSyDaGmWKa4JsXZ-HjGw7ISLn_3namBGewQe",
        box: CGRect(x: 20, y: 80, width: 600, height: 18)),
      PIIOCRLine(
        text: "Commit abc1234 merged to main",
        box: CGRect(x: 20, y: 110, width: 300, height: 18)),
    ]
    let masked = try maskedSubstrings(for: lines)
    XCTAssertEqual(masked[0], [jwt])
    XCTAssertTrue(masked[1].contains(where: { $0.contains("S3cr3tPass99") }))
    XCTAssertTrue(masked[2].contains(where: { $0.contains("AIzaSyDaGmWKa4JsXZ") }))
    XCTAssertTrue(masked[3].isEmpty, "Normal git commit line must not be masked")
  }

  func testGermanAndEnglishSpatialLabelContextAndPlaceholders() throws {
    let lines = [
      // Label directly above password field
      PIIOCRLine(text: "Passwort", box: CGRect(x: 40, y: 100, width: 90, height: 18)),
      PIIOCRLine(text: "SonneMond42!", box: CGRect(x: 40, y: 126, width: 140, height: 18)),
      // Label directly left of CVV
      PIIOCRLine(text: "CVV", box: CGRect(x: 40, y: 180, width: 40, height: 18)),
      PIIOCRLine(text: "742", box: CGRect(x: 110, y: 180, width: 40, height: 18)),
      // Placeholder next to password label should NOT be masked
      PIIOCRLine(text: "Password: Enter password", box: CGRect(x: 40, y: 230, width: 220, height: 18)),
      // German Steuer-ID inline
      PIIOCRLine(text: "Steuer-ID: 12 345 678 901", box: CGRect(x: 40, y: 260, width: 240, height: 18)),
    ]

    let masked = try maskedSubstrings(for: lines)
    XCTAssertTrue(masked[0].isEmpty)
    XCTAssertEqual(masked[1], ["SonneMond42!"])
    XCTAssertTrue(masked[2].isEmpty)
    XCTAssertEqual(masked[3], ["742"])
    XCTAssertTrue(masked[4].isEmpty, "Placeholder text must not be masked")
    XCTAssertEqual(masked[5], ["12 345 678 901"])
  }

  func testLocalModelStoreLoadsMaskerAndPixelatesImage() throws {
    let masker = try PrivacyShieldModelStore.loadMasker(version: PrivacyShieldModelStore.localVersion)
    XCTAssertNotNil(masker)

    let context = CGContext(
      data: nil, width: 120, height: 60, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)
    let image = try XCTUnwrap(context?.makeImage())
    let pixelated = PrivacyShieldPixelator.pixelate(image, rects: [CGRect(x: 10, y: 10, width: 50, height: 20)])
    XCTAssertNotNil(pixelated)
  }
}

import Foundation
import Testing
@testable import MFSyncKit

@Suite("Regression — ordinary least squares")
struct RegressionTests {
    private func isClose(_ a: Double, _ b: Double, tol: Double = 1e-9) -> Bool { abs(a - b) <= tol }

    @Test("fits a perfect line exactly with zero slope error")
    func perfectLine() throws {
        // y = 2x + 1
        let line = try #require(Regression.ols(x: [0, 1, 2, 3], y: [1, 3, 5, 7]))
        #expect(isClose(line.slope, 2.0))
        #expect(isClose(line.intercept, 1.0))
        #expect(isClose(line.slopeStdError, 0.0))
    }

    @Test("recovers slope, intercept and slope std-error on noisy data")
    func noisyData() throws {
        // x=[0..4], y=[1,3,2,5,4]: slope 0.8, intercept 1.4,
        // SSE 3.6 → s²=1.2 → slopeStdError = sqrt(1.2/10) = 0.3464101615…
        let line = try #require(Regression.ols(x: [0, 1, 2, 3, 4], y: [1, 3, 2, 5, 4]))
        #expect(isClose(line.slope, 0.8))
        #expect(isClose(line.intercept, 1.4))
        #expect(isClose(line.slopeStdError, 0.34641016151377546, tol: 1e-12))
    }

    @Test("negative slope is recovered (the expenditure sign case)")
    func negativeSlope() throws {
        // y = -100x + 5000 — mirrors E = -slope in the expenditure fit
        let line = try #require(Regression.ols(x: [0, 1, 2, 3], y: [5000, 4900, 4800, 4700]))
        #expect(isClose(line.slope, -100.0))
        #expect(isClose(line.intercept, 5000.0))
    }

    @Test("returns nil when there are fewer than two points")
    func tooFewPoints() {
        #expect(Regression.ols(x: [], y: []) == nil)
        #expect(Regression.ols(x: [1], y: [2]) == nil)
    }

    @Test("returns nil when x has no variance (vertical, unfittable)")
    func noVarianceInX() {
        #expect(Regression.ols(x: [3, 3, 3], y: [1, 2, 3]) == nil)
    }

    @Test("returns nil when x and y lengths differ")
    func mismatchedLengths() {
        #expect(Regression.ols(x: [0, 1, 2], y: [1, 2]) == nil)
    }
}

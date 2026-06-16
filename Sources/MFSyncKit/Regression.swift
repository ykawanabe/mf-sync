import Foundation

/// Ordinary least squares for the expenditure estimator — fits `y = slope·x +
/// intercept` and reports the slope's standard error (which becomes the
/// expenditure confidence band).
public enum Regression {
    public struct Line: Equatable, Sendable {
        public let slope: Double
        public let intercept: Double
        /// Standard error of the slope estimate (0 for an exact / 2-point fit).
        public let slopeStdError: Double

        public init(slope: Double, intercept: Double, slopeStdError: Double) {
            self.slope = slope
            self.intercept = intercept
            self.slopeStdError = slopeStdError
        }
    }

    /// OLS of `y` on `x`. Returns nil if the inputs differ in length, have
    /// fewer than two points, or x has no variance.
    public static func ols(x: [Double], y: [Double]) -> Line? {
        let n = x.count
        guard n == y.count, n >= 2 else { return nil }

        let count = Double(n)
        let xMean = x.reduce(0, +) / count
        let yMean = y.reduce(0, +) / count

        var sxx = 0.0, sxy = 0.0
        for i in 0..<n {
            let dx = x[i] - xMean
            sxx += dx * dx
            sxy += dx * (y[i] - yMean)
        }
        guard sxx > 0 else { return nil }

        let slope = sxy / sxx
        let intercept = yMean - slope * xMean

        var sse = 0.0
        for i in 0..<n {
            let residual = y[i] - (intercept + slope * x[i])
            sse += residual * residual
        }
        // slopeStdError = sqrt( (SSE/(n-2)) / Sxx ). With n == 2 the fit is exact
        // (0 residual degrees of freedom) — report 0 rather than divide by zero.
        let slopeStdError = n > 2 ? ((sse / Double(n - 2)) / sxx).squareRoot() : 0

        return Line(slope: slope, intercept: intercept, slopeStdError: slopeStdError)
    }
}

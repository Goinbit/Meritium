// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * Meritium Math Library / Meritium 数学库
 * 提供优化的数学运算，特别是平方根和防溢出的乘除运算
 * Provides optimized math operations, especially sqrt and safe multiply-divide
 */

/**
 * @title MeritiumMath
 * @dev Gas 优化的数学库，用于 PoAW 评分、DAO 投票权重等计算
 * Gas-optimized math library for PoAW scoring, DAO voting power calculation, etc.
 */
library MeritiumMath {
    /**
     * 计算整数的平方根（使用牛顿法）
     * Calculate integer square root using Newton's method
     * 用于 DAO 二次方投票的计算 / Used for DAO quadratic voting calculation
     *
     * @param x 输入数值 / Input number
     * @return y 平方根结果 / Square root result
     *
     * @dev 时间复杂度为 O(log x)，Gas 效率高
     * Time complexity O(log x), highly gas efficient
     *
     */
    function sqrt(uint256 x) internal pure returns (uint256 y) {
        if (x == 0) return 0;
        if (x == 1) return 1;

        // 使用 Babylonian 方法 / Use Babylonian method
        uint256 z = (x + 1) / 2;
        y = x;

        unchecked {
            while (z < y) {
                y = z;
                z = (x / z + z) / 2;
            }
        }
    }

    /**
     * 防溢出的乘法和除法：(a * b) / c
     * Safe multiply and divide: (a * b) / c
     * 防止中间计算溢出 / Prevents overflow in intermediate calculations
     *
     * @param a 被乘数 / Multiplicand
     * @param b 乘数 / Multiplier
     * @param c 除数 / Divisor
     * @return 结果 / Result
     * @dev 如果 c == 0 则回滚 / Reverts if c == 0
     *
     */
    function mulDiv(
        uint256 a,
        uint256 b,
        uint256 c
    ) internal pure returns (uint256) {
        require(c != 0, "MeritiumMath: division by zero");

        unchecked {
            uint256 prod0;
            uint256 prod1;

            assembly {
                let mm := mulmod(a, b, not(0))
                prod0 := mul(a, b)
                prod1 := sub(sub(mm, prod0), lt(mm, prod0))
            }

            if (prod1 == 0) {
                return prod0 / c;
            }

            require(prod1 < c, "MeritiumMath: overflow");

            uint256 remainder;
            assembly {
                remainder := mod(prod0, c)
                prod0 := div(prod0, c)
                let rounding := mul(remainder, gt(remainder, 0))
                prod0 := add(prod0, gt(rounding, 0))
            }

            return prod0;
        }
    }

    /**
     * 防溢出的乘法：a * b
     * Safe multiplication: a * b
     *
     * @param a 被乘数 / Multiplicand
     * @param b 乘数 / Multiplier
     * @return 乘积，如果溢出则回滚 / Product, reverts on overflow
     */
    function mulSafe(uint256 a, uint256 b) internal pure returns (uint256) {
        unchecked {
            if (a == 0) return 0;
            uint256 c = a * b;
            require(c / a == b, "MeritiumMath: multiplication overflow");
            return c;
        }
    }

    /**
     * 最小值 / Minimum value
     *
     * @param a 第一个数值 / First value
     * @param b 第二个数值 / Second value
     * @return 较小的数值 / Smaller value
     */
    function min(uint256 a, uint256 b) internal pure returns (uint256) {
        return a < b ? a : b;
    }

    /**
     * 最大值 / Maximum value
     *
     * @param a 第一个数值 / First value
     * @param b 第二个数值 / Second value
     * @return 较大的数值 / Larger value
     */
    function max(uint256 a, uint256 b) internal pure returns (uint256) {
        return a > b ? a : b;
    }

    /**
     * 限制数值在指定范围内 / Clamp value between min and max
     *
     * @param value 原始值 / Original value
     * @param minValue 最小值 / Minimum value
     * @param maxValue 最大值 / Maximum value
     * @return 限制后的值 / Clamped value
     */
    function clamp(
        uint256 value,
        uint256 minValue,
        uint256 maxValue
    ) internal pure returns (uint256) {
        require(minValue <= maxValue, "MeritiumMath: invalid range");
        if (value < minValue) return minValue;
        if (value > maxValue) return maxValue;
        return value;
    }

    /**
     * 计算百分比：(value * percentage) / 100
     * Calculate percentage: (value * percentage) / 100
     *
     * @param value 原始值 / Original value
     * @param pct 百分比 (0-100) / Percentage (0-100)
     * @return 百分比结果 / Percentage result
     */
    function percentage(uint256 value, uint256 pct)
        internal
        pure
        returns (uint256)
    {
        require(pct <= 100, "MeritiumMath: invalid percentage");
        return mulDiv(value, pct, 100);
    }

    /**
     * 计算比例值：(value * numerator) / denominator
     * Calculate proportion: (value * numerator) / denominator
     *
     * @param value 原始值 / Original value
     * @param numerator 分子 / Numerator
     * @param denominator 分母 / Denominator
     * @return 比例结果 / Proportion result
     */
    function proportion(
        uint256 value,
        uint256 numerator,
        uint256 denominator
    ) internal pure returns (uint256) {
        return mulDiv(value, numerator, denominator);
    }

    /**
     * 计算几何平均数：sqrt(a * b)
     * Calculate geometric mean: sqrt(a * b)
     * 用于平衡两个数值 / Used for balancing two values
     *
     * @param a 第一个数值 / First value
     * @param b 第二个数值 / Second value
     * @return 几何平均数 / Geometric mean
     */
    function geometricMean(uint256 a, uint256 b) internal pure returns (uint256) {
        if (a == 0 || b == 0) return 0;
        return sqrt(a * b);
    }

    /**
     * 四舍五入除法：a / b 四舍五入
     * Rounded division: a / b rounded
     *
     * @param a 被除数 / Dividend
     * @param b 除数 / Divisor
     * @return 四舍五入结果 / Rounded result
     */
    function divRound(uint256 a, uint256 b) internal pure returns (uint256) {
        require(b != 0, "MeritiumMath: division by zero");
        return (a + b / 2) / b;
    }

    /**
     * 向上取整除法：ceil(a / b)
     * Ceiling division: ceil(a / b)
     *
     * @param a 被除数 / Dividend
     * @param b 除数 / Divisor
     * @return 向上取整结果 / Ceiling result
     */
    function divCeil(uint256 a, uint256 b) internal pure returns (uint256) {
        require(b != 0, "MeritiumMath: division by zero");
        return (a + b - 1) / b;
    }

    /**
     * 绝对值 (对于 int256)
     * Absolute value (for int256)
     *
     * @param x 输入值 / Input value
     * @return 绝对值 / Absolute value
     */
    function abs(int256 x) internal pure returns (uint256) {
        return uint256(x >= 0 ? x : -x);
    }

    /**
     * 检查加法是否会溢出
     * Check if addition would overflow
     *
     * @param a 第一个加数 / First addend
     * @param b 第二个加数 / Second addend
     * @return 是否会溢出 / Whether it would overflow
     */
    function addWouldOverflow(uint256 a, uint256 b) internal pure returns (bool) {
        unchecked {
            return a + b < a;
        }
    }

    /**
     * 指数运算：x^n
     * Exponentiation: x^n
     *
     * @param x 底数 / Base
     * @param n 指数 / Exponent
     * @return 结果 / Result
     */
    function pow(uint256 x, uint256 n) internal pure returns (uint256) {
        uint256 result = 1;
        uint256 base = x;

        unchecked {
            while (n > 0) {
                if (n % 2 == 1) {
                    result = mulSafe(result, base);
                }
                base = mulSafe(base, base);
                n /= 2;
            }
        }

        return result;
    }
}

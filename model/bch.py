"""BCH(31,21), coefficients indexed by powers of x (LSB = x**0)."""

N, K, R = 31, 21, 10
GENERATOR = 0x769
FIELD_POLY = 0x25


def poly_mod(dividend: int, divisor: int = GENERATOR) -> int:
    """Long division over GF(2)."""
    while dividend.bit_length() >= divisor.bit_length():
        dividend ^= divisor << (dividend.bit_length() - divisor.bit_length())
    return dividend


def encode(message: int) -> int:
    if not 0 <= message < 1 << K:
        raise ValueError("message must contain 21 bits")
    shifted = message << R
    return shifted ^ poly_mod(shifted)


# Independently checked against a shift-register recurrence in test_model.py.
H_COLUMNS = tuple(poly_mod(1 << i) for i in range(N))


def syndrome(word: int, columns: tuple[int, ...] = H_COLUMNS) -> int:
    result = 0
    for i, column in enumerate(columns):
        if (word >> i) & 1:
            result ^= column
    return result


def gf32_mul(a: int, b: int) -> int:
    result = 0
    while b:
        if b & 1:
            result ^= a
        a <<= 1
        if a & 0x20:
            a ^= FIELD_POLY
        b >>= 1
    return result


def derive_generator() -> int:
    """Multiply (x + alpha**i) for the binary conjugates of roots 1..4."""
    exponents = set()
    for root in range(1, 5):
        exponent = root
        while exponent not in exponents:
            exponents.add(exponent)
            exponent = (2 * exponent) % 31
    alpha = [1]
    for _ in range(30):
        alpha.append(gf32_mul(alpha[-1], 2))
    coefficients = [1]
    for exponent in sorted(exponents):
        product = [0] * (len(coefficients) + 1)
        for i, coefficient in enumerate(coefficients):
            product[i] ^= gf32_mul(coefficient, alpha[exponent])
            product[i + 1] ^= coefficient
        coefficients = product
    if any(coefficient not in (0, 1) for coefficient in coefficients):
        raise AssertionError("conjugate product is not a binary polynomial")
    return sum(coefficient << i for i, coefficient in enumerate(coefficients))

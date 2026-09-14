import {
  formatAddress,
  formatDuration,
  formatLargeNumber,
  formatMTC,
} from './formatter';

describe('formatter utils', () => {
  it('formats MTC from wei', () => {
    expect(formatMTC(1_230_000_000_000_000_000n)).toBe('1.23 MTC');
  });

  it('shortens address with default chars', () => {
    expect(formatAddress('0x1234567890abcdef1234567890abcdef12345678')).toBe(
      '0x1234...345678'
    );
  });

  it('formats duration in d/h/m', () => {
    expect(formatDuration(90061)).toBe('1d 1h 1m');
  });

  it('formats large numbers with suffix', () => {
    expect(formatLargeNumber(1_500_000)).toBe('1.5M');
  });
});

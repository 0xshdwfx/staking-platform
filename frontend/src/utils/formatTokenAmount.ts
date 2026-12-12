import { formatEther, parseEther } from 'viem';

const MIN_DISPLAY_AMOUNT = parseEther('0.0001');

export function formatTokenAmount(amount: bigint | undefined): string {
	if (!amount) return '0';
	if (amount < MIN_DISPLAY_AMOUNT) return '< 0.0001';
	return parseFloat(formatEther(amount)).toFixed(4);
}

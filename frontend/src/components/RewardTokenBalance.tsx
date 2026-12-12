import { useRewardTokenBalance } from '../hooks/useRewardTokenBalance';
import { useRewardTokenSymbol } from '../hooks/useRewardTokenSymbol';
import { formatTokenAmount } from '../utils/formatTokenAmount';

export function RewardTokenBalance() {
	const { rewardTokenBalance, isLoading, error } = useRewardTokenBalance();
	const { symbol: rewardTokenSymbol } = useRewardTokenSymbol();

	if (isLoading)
		return <div className='text-slate-400'>Loading balance...</div>;
	if (error) return <div className='text-red-400'>Error loading balance</div>;

	const displayAmount = formatTokenAmount(rewardTokenBalance);

	return (
		<div>
			<h3 className='text-sm font-semibold uppercase tracking-wide text-slate-400 mb-4'>
				RWT Balance
			</h3>
			<p className='text-4xl font-bold text-white mb-2'>{displayAmount}</p>
			<p className='text-sm text-slate-400'>{rewardTokenSymbol}</p>
		</div>
	);
}

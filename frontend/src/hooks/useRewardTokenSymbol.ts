import { useReadContract } from 'wagmi';
import { CONTRACT_ADDRESSES, REWARD_TOKEN_ABI } from '../config/contracts';

export function useRewardTokenSymbol() {
	const {
		data: symbol,
		isLoading,
		error,
	} = useReadContract({
		address: CONTRACT_ADDRESSES.rewardToken,
		abi: REWARD_TOKEN_ABI,
		functionName: 'symbol',
	});

	return {
		symbol: symbol || 'RWT', // default to 'RWT' if not loaded
		isLoading,
		error,
	};
}

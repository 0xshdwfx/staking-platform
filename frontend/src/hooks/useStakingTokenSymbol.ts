import { useReadContract } from 'wagmi';
import { CONTRACT_ADDRESSES, STAKING_TOKEN_ABI } from '../config/contracts';

export function useStakingTokenSymbol() {
	const {
		data: symbol,
		isLoading,
		error,
	} = useReadContract({
		address: CONTRACT_ADDRESSES.stakingToken,
		abi: STAKING_TOKEN_ABI,
		functionName: 'symbol',
	});

	return {
		symbol: symbol || 'STK', // default to 'STK' if not loaded
		isLoading,
		error,
	};
}

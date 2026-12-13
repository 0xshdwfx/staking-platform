import { useReadContract, useAccount } from 'wagmi';
import { CONTRACT_ADDRESSES, STAKING_TOKEN_ABI } from '../config/contracts';

export function useStakingTokenAllowance() {
	const { address } = useAccount();

	const { data: allowance, refetch } = useReadContract({
		address: CONTRACT_ADDRESSES.stakingToken,
		abi: STAKING_TOKEN_ABI,
		functionName: 'allowance',
		args: address ? [address, CONTRACT_ADDRESSES.staking] : undefined,
		query: {
			enabled: !!address,
			refetchInterval: 1000,
			refetchOnMount: true,
			refetchOnWindowFocus: true,
		},
	});

	return {
		allowance,
		refetch,
	};
}

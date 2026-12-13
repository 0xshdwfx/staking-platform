import { useReadContract, useAccount } from 'wagmi';
import { CONTRACT_ADDRESSES, STAKING_ABI } from '../config/contracts';

export function usePendingRewards() {
	const { address } = useAccount();

	const {
		data: pendingRewards,
		isLoading,
		error,
		refetch,
	} = useReadContract({
		address: CONTRACT_ADDRESSES.staking as `0x${string}`,
		abi: STAKING_ABI,
		functionName: 'earned',
		args: address ? [address] : undefined,
		query: {
			enabled: !!address,
			refetchInterval: 3000,
		},
	}) as {
		data?: bigint;
		isLoading: boolean;
		error: unknown;
		refetch: Function;
	};

	return {
		pendingRewards: pendingRewards as bigint | undefined,
		isLoading,
		error,
		refetch,
	};
}

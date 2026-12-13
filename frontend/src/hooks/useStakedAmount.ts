import { useReadContract, useAccount } from 'wagmi';
import { CONTRACT_ADDRESSES, STAKING_ABI } from '../config/contracts';
import type { UserInfo } from '../types/contracts';

export function useStakedAmount() {
	const { address } = useAccount();

	const {
		data: userInfo,
		isLoading,
		error,
		refetch,
	} = useReadContract({
		address: CONTRACT_ADDRESSES.staking as `0x${string}`,
		abi: STAKING_ABI,
		functionName: 'getUserInfo',
		args: address ? [address] : undefined,
		query: {
			enabled: !!address, // Only query if address exists
			refetchInterval: 3000, // Refetch every 3 seconds
		},
	}) as {
		data?: UserInfo;
		isLoading: boolean;
		error: unknown;
		refetch: Function;
	};

	// extract stakedAmount field from the returned struct
	const stakedAmount = userInfo?.stakedAmount;

	return {
		stakedAmount: stakedAmount as bigint | undefined,
		isLoading,
		error,
		refetch,
	};
}

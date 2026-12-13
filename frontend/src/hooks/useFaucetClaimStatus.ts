import { useAccount, useReadContract } from 'wagmi';
import { sepolia } from 'wagmi/chains';
import { CONTRACT_ADDRESSES, STK_FAUCET_ABI } from '../config/contracts';

export function useFaucetClaimStatus() {
	const { address } = useAccount();

	const {
		data: hasClaimed,
		isLoading,
		error,
		refetch,
	} = useReadContract({
		address: CONTRACT_ADDRESSES.faucet,
		chainId: sepolia.id,
		abi: STK_FAUCET_ABI,
		functionName: 'hasClaimed',
		args: address ? [address] : undefined,
		query: {
			enabled: !!address,
			refetchInterval: false,
		},
	});

	return {
		hasClaimed,
		isLoading,
		error,
		refetch,
	};
}

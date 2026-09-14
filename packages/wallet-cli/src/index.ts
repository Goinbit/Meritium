/**
 * Meritium Wallet CLI Library Export / Meritium 钱包 CLI 库导出
 */

import { MeritiumWallet } from "./wallet";
import { KeystoreManager } from "./keystore";
export { MeritiumWallet, WalletKeyInfo } from "./wallet";
export { KeystoreManager, WalletInfo } from "./keystore";
export {
  validatePassword,
  validateMnemonic,
  secureWipe,
  generateEntropy,
  validateAddress,
  validatePrivateKey,
  calculateFileHash,
  calculateFileHmac,
  PasswordValidationResult,
} from "./security";

export default {
  MeritiumWallet,
  KeystoreManager,
};

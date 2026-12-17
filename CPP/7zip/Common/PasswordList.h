// PasswordList.h
// 7zip-extended: helpers for the -fp{File} password list
// by keklick1337

#ifndef ZIP7_INC_PASSWORD_LIST_H
#define ZIP7_INC_PASSWORD_LIST_H

#include "../../Common/MyCom.h"
#include "../IPassword.h"

// Returns true, if the callback goes through a password list (-fp switch).
// In that case the archive handlers decode encrypted data into a temporary
// stream first and check the CRC before anything is written to the output files,
// so that a wrong password never produces files or error messages.
inline bool PasswordList_IsUsed(ICryptoGetNextPassword *getNextPassword)
{
  if (!getNextPassword)
    return false;
  Int32 isUsed = 0;
  if (getNextPassword->CryptoPasswordListIsUsed(&isUsed) != S_OK)
    isUsed = 0;
  return (isUsed != 0);
}

// Asks for the next password of the list.
// Returns false, if there is no next password (the list is finished).
inline bool PasswordList_GetNext(ICryptoGetNextPassword *getNextPassword)
{
  if (!getNextPassword)
    return false;
  CMyComBSTR_Wipe password;
  if (getNextPassword->CryptoGetNextPassword(&password) != S_OK)
    return false;
  return (password && *password != 0);
}

// Data up to this size is decoded into memory for the password check,
// bigger data is decoded twice (first time into a stream that discards everything).
const UInt64 kPasswordList_VerifyInMem_MaxSize =
    (sizeof(size_t) < 8) ? ((UInt64)1 << 28) : ((UInt64)1 << 30);

#endif

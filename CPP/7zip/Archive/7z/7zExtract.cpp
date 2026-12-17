// 7zExtract.cpp

#include "StdAfx.h"

#include "../../../../C/7zCrc.h"

#include "../../../Common/ComTry.h"

#include "../../Common/ProgressUtils.h"
// by keklick1337
#include "../../Common/PasswordList.h"
#include "../../Common/StreamUtils.h"
#include "../../Common/StreamObjects.h"
#include "../Common/OutStreamWithCRC.h"

#include "7zDecode.h"
#include "7zHandler.h"

// EXTERN_g_ExternalCodecs

namespace NArchive {
namespace N7z {

Z7_CLASS_IMP_COM_1(
  CFolderOutStream
  , ISequentialOutStream
  /* , ICompressGetSubStreamSize */
)
  CMyComPtr<ISequentialOutStream> _stream;
public:
  bool TestMode;
  bool CheckCrc;
private:
  bool _fileIsOpen;
  bool _calcCrc;
  UInt32 _crc;
  UInt64 _rem;

  const UInt32 *_indexes;
  // unsigned _startIndex;
  unsigned _numFiles;
  unsigned _fileIndex;

  HRESULT OpenFile(bool isCorrupted = false);
  HRESULT CloseFile_and_SetResult(Int32 res);
  HRESULT CloseFile();
  HRESULT ProcessEmptyFiles();

public:
  const CDbEx *_db;
  CMyComPtr<IArchiveExtractCallback> ExtractCallback;

  bool ExtraWriteWasCut;

  CFolderOutStream():
      TestMode(false),
      CheckCrc(true)
      {}

  HRESULT Init(unsigned startIndex, const UInt32 *indexes, unsigned numFiles);
  HRESULT FlushCorrupted(Int32 callbackOperationResult);

  bool WasWritingFinished() const { return _numFiles == 0; }
};


HRESULT CFolderOutStream::Init(unsigned startIndex, const UInt32 *indexes, unsigned numFiles)
{
  // _startIndex = startIndex;
  _fileIndex = startIndex;
  _indexes = indexes;
  _numFiles = numFiles;
  
  _fileIsOpen = false;
  ExtraWriteWasCut = false;
  
  return ProcessEmptyFiles();
}

HRESULT CFolderOutStream::OpenFile(bool isCorrupted)
{
  const CFileItem &fi = _db->Files[_fileIndex];
  const UInt32 nextFileIndex = (_indexes ? *_indexes : _fileIndex);
  Int32 askMode = (_fileIndex == nextFileIndex) ? TestMode ?
      NExtract::NAskMode::kTest :
      NExtract::NAskMode::kExtract :
      NExtract::NAskMode::kSkip;

  if (isCorrupted
      && askMode == NExtract::NAskMode::kExtract
      && !_db->IsItemAnti(_fileIndex)
      && !fi.IsDir)
    askMode = NExtract::NAskMode::kTest;
  
  CMyComPtr<ISequentialOutStream> realOutStream;
  RINOK(ExtractCallback->GetStream(_fileIndex, &realOutStream, askMode))
  
  _stream = realOutStream;
  _crc = CRC_INIT_VAL;
  _calcCrc = (CheckCrc && fi.CrcDefined && !fi.IsDir);

  _fileIsOpen = true;
  _rem = fi.Size;
  
  if (askMode == NExtract::NAskMode::kExtract
      && !realOutStream
      && !_db->IsItemAnti(_fileIndex)
      && !fi.IsDir)
    askMode = NExtract::NAskMode::kSkip;
  return ExtractCallback->PrepareOperation(askMode);
}

HRESULT CFolderOutStream::CloseFile_and_SetResult(Int32 res)
{
  _stream.Release();
  _fileIsOpen = false;
  
  if (!_indexes)
    _numFiles--;
  else if (*_indexes == _fileIndex)
  {
    _indexes++;
    _numFiles--;
  }

  _fileIndex++;
  return ExtractCallback->SetOperationResult(res);
}

HRESULT CFolderOutStream::CloseFile()
{
  const CFileItem &fi = _db->Files[_fileIndex];
  return CloseFile_and_SetResult((!_calcCrc || fi.Crc == CRC_GET_DIGEST(_crc)) ?
      NExtract::NOperationResult::kOK :
      NExtract::NOperationResult::kCRCError);
}

HRESULT CFolderOutStream::ProcessEmptyFiles()
{
  while (_numFiles != 0 && _db->Files[_fileIndex].Size == 0)
  {
    RINOK(OpenFile())
    RINOK(CloseFile())
  }
  return S_OK;
}

Z7_COM7F_IMF(CFolderOutStream::Write(const void *data, UInt32 size, UInt32 *processedSize))
{
  if (processedSize)
    *processedSize = 0;
  
  while (size != 0)
  {
    if (_fileIsOpen)
    {
      UInt32 cur = (size < _rem ? size : (UInt32)_rem);
      if (_calcCrc)
      {
        const UInt32 k_Step = (UInt32)1 << 20;
        if (cur > k_Step)
          cur = k_Step;
      }
      HRESULT result = S_OK;
      if (_stream)
        result = _stream->Write(data, cur, &cur);
      if (_calcCrc)
        _crc = CrcUpdate(_crc, data, cur);
      if (processedSize)
        *processedSize += cur;
      data = (const Byte *)data + cur;
      size -= cur;
      _rem -= cur;
      if (_rem == 0)
      {
        RINOK(CloseFile())
        RINOK(ProcessEmptyFiles())
      }
      RINOK(result)
      if (cur == 0)
        break;
      continue;
    }
  
    RINOK(ProcessEmptyFiles())
    if (_numFiles == 0)
    {
      // we support partial extracting
      /*
      if (processedSize)
        *processedSize += size;
      break;
      */
      ExtraWriteWasCut = true;
      // return S_FALSE;
      return k_My_HRESULT_WritingWasCut;
    }
    RINOK(OpenFile())
  }
  
  return S_OK;
}

HRESULT CFolderOutStream::FlushCorrupted(Int32 callbackOperationResult)
{
  while (_numFiles != 0)
  {
    if (_fileIsOpen)
    {
      RINOK(CloseFile_and_SetResult(callbackOperationResult))
    }
    else
    {
      RINOK(OpenFile(true))
    }
  }
  return S_OK;
}

// by keklick1337 \/
// Checks the CRCs of the files [firstFile, firstFile + numFiles) in the decoded data of a folder.
// The sizes of these files sum up to dataSize. Files without a CRC are not checked.
static bool CheckFilesCrc(const CDbEx &db, UInt32 firstFile, UInt32 numFiles,
    const Byte *data, size_t dataSize)
{
  size_t pos = 0;
  for (; numFiles != 0; firstFile++, numFiles--)
  {
    const CFileItem &fi = db.Files[firstFile];
    const UInt64 size = fi.Size;
    if (size > dataSize - pos)
      return false;
    if (fi.CrcDefined && !fi.IsDir)
      if (CrcCalc(data + pos, (size_t)size) != fi.Crc)
        return false;
    pos += (size_t)size;
  }
  return (pos == dataSize);
}
// by keklick1337 /\~

/*
Z7_COM7F_IMF(CFolderOutStream::GetSubStreamSize(UInt64 subStream, UInt64 *value))
{
  *value = 0;
  // const unsigned numFiles_Original = _numFiles + _fileIndex - _startIndex;
  const unsigned numFiles_Original = _numFiles;
  if (subStream >= numFiles_Original)
    return S_FALSE; // E_FAIL;
  *value = _db->Files[_startIndex + (unsigned)subStream].Size;
  return S_OK;
}
*/


Z7_COM7F_IMF(CHandler::Extract(const UInt32 *indices, UInt32 numItems,
    Int32 testModeSpec, IArchiveExtractCallback *extractCallbackSpec))
{
  // for GCC
  // CFolderOutStream *folderOutStream = new CFolderOutStream;
  // CMyComPtr<ISequentialOutStream> outStream(folderOutStream);

  COM_TRY_BEGIN
  
  CMyComPtr<IArchiveExtractCallback> extractCallback = extractCallbackSpec;
  
  UInt64 importantTotalUnpacked = 0;

  // numItems = (UInt32)(Int32)-1;

  const bool allFilesMode = (numItems == (UInt32)(Int32)-1);
  if (allFilesMode)
    numItems = _db.Files.Size();

  if (numItems == 0)
    return S_OK;

  {
    CNum prevFolder = kNumNoIndex;
    UInt32 nextFile = 0;
    
    UInt32 i;
    
    for (i = 0; i < numItems; i++)
    {
      const UInt32 fileIndex = allFilesMode ? i : indices[i];
      const CNum folderIndex = _db.FileIndexToFolderIndexMap[fileIndex];
      if (folderIndex == kNumNoIndex)
        continue;
      if (folderIndex != prevFolder || fileIndex < nextFile)
        nextFile = _db.FolderStartFileIndex[folderIndex];
      for (CNum index = nextFile; index <= fileIndex; index++)
        importantTotalUnpacked += _db.Files[index].Size;
      nextFile = fileIndex + 1;
      prevFolder = folderIndex;
    }
  }

  RINOK(extractCallback->SetTotal(importantTotalUnpacked))

  CMyComPtr2_Create<ICompressProgressInfo, CLocalProgress> lps;
  lps->Init(extractCallback, false);

  CDecoder decoder(
    #if !defined(USE_MIXER_MT)
      false
    #elif !defined(USE_MIXER_ST)
      true
    #elif !defined(Z7_7Z_SET_PROPERTIES)
      #ifdef Z7_ST
        false
      #else
        true
      #endif
    #else
      _useMultiThreadMixer
    #endif
    );

  UInt64 curPacked, curUnpacked;

  CMyComPtr<IArchiveExtractCallbackMessage2> callbackMessage;
  extractCallback.QueryInterface(IID_IArchiveExtractCallbackMessage2, &callbackMessage);

  CFolderOutStream *folderOutStream = new CFolderOutStream;
  CMyComPtr<ISequentialOutStream> outStream(folderOutStream);

  folderOutStream->_db = &_db;
  folderOutStream->ExtractCallback = extractCallback;
  folderOutStream->TestMode = (testModeSpec != 0);
  folderOutStream->CheckCrc = (_crcSize != 0);

  for (UInt32 i = 0;; lps->OutSize += curUnpacked, lps->InSize += curPacked)
  {
    RINOK(lps->SetCur())

    if (i >= numItems)
      break;

    curUnpacked = 0;
    curPacked = 0;

    UInt32 fileIndex = allFilesMode ? i : indices[i];
    const CNum folderIndex = _db.FileIndexToFolderIndexMap[fileIndex];

    UInt32 numSolidFiles = 1;
    #ifndef Z7_NO_CRYPTO
    UInt32 verify_firstFile = 0, verify_numFiles = 0; // by keklick1337
    #endif

    if (folderIndex != kNumNoIndex)
    {
      curPacked = _db.GetFolderFullPackSize(folderIndex);
      UInt32 nextFile = fileIndex + 1;
      fileIndex = _db.FolderStartFileIndex[folderIndex];
      UInt32 k;

      for (k = i + 1; k < numItems; k++)
      {
        const UInt32 fileIndex2 = allFilesMode ? k : indices[k];
        if (_db.FileIndexToFolderIndexMap[fileIndex2] != folderIndex
            || fileIndex2 < nextFile)
          break;
        nextFile = fileIndex2 + 1;
      }
      
      numSolidFiles = k - i;
      
      for (k = fileIndex; k < nextFile; k++)
        curUnpacked += _db.Files[k].Size;

      // by keklick1337: the files whose data is decoded by this iteration of the loop
      #ifndef Z7_NO_CRYPTO
      verify_firstFile = fileIndex;
      verify_numFiles = nextFile - fileIndex;
      #endif
    }

    {
      const HRESULT result = folderOutStream->Init(fileIndex,
          allFilesMode ? NULL : indices + i,
          numSolidFiles);

      i += numSolidFiles;

      RINOK(result)
    }

    if (folderOutStream->WasWritingFinished())
    {
      // for debug: to test zero size stream unpacking
      // if (folderIndex == kNumNoIndex)  // enable this check for debug
      continue;
    }

    if (folderIndex == kNumNoIndex)
      return E_FAIL;

    #ifndef Z7_NO_CRYPTO
    CMyComPtr<ICryptoGetTextPassword> getTextPassword;
    CMyComPtr<ICryptoGetNextPassword> getNextPassword; // by abc321
    if (extractCallback)
      extractCallback.QueryInterface(IID_ICryptoGetTextPassword, &getTextPassword);
    if (extractCallback) // by abc321
      extractCallback.QueryInterface(IID_ICryptoGetNextPassword, &getNextPassword); // by abc321
    #endif

    try
    {
      #ifndef Z7_NO_CRYPTO
        bool isEncrypted = false;
        bool passwordIsDefined = false;
        UString_Wipe password;

        // by keklick1337 \/
        // The password list (-fp). An archive WITHOUT encrypted headers learns the password
        // only here, when its data is decoded. If the list is used, the folder is decoded into
        // a temporary stream first and the CRCs of the files are checked there. Only a folder
        // that passed the check is written to the output files, so a wrong password produces
        // neither files nor error messages, and the next password of the list is tried.
        // Small folders are kept in memory, big ones are decoded twice.
        const bool verifyPassword =
            (folderIndex != kNumNoIndex)
            && getNextPassword
            && IsFolderEncrypted(folderIndex)
            && PasswordList_IsUsed(getNextPassword);
        
        bool useMem = false;
        bool useDiscard = false;
        CByteBuffer memBuf;
        CMyComPtr2_Create<ISequentialOutStream, CBufPtrSeqOutStream> memStream;
        CMyComPtr2_Create<ISequentialOutStream, COutStreamWithCRC> discardStream;
        if (verifyPassword && curUnpacked <= kPasswordList_VerifyInMem_MaxSize)
        {
          try
          {
            memBuf.Alloc((size_t)curUnpacked);
            useMem = true;
          }
          catch (...)
          {
            memBuf.Alloc(0);
            useMem = false;
          }
        }
        if (verifyPassword && !useMem)
          useDiscard = true;
      #endif

      bool dataAfterEnd_Error = false;
      HRESULT result = S_OK;

      for (;;)
      {
        dataAfterEnd_Error = false;
        
        CMyComPtr<ISequentialOutStream> decodeStream = outStream;
        #ifndef Z7_NO_CRYPTO
        if (useMem)
        {
          memStream->Init(memBuf, memBuf.Size());
          decodeStream = memStream;
        }
        else if (useDiscard)
        {
          discardStream->SetStream(NULL);
          discardStream->Init(true);
          decodeStream = discardStream;
        }
        #endif
        
        result = decoder.Decode(
            EXTERNAL_CODECS_VARS
            _inStream,
            _db.ArcInfo.DataStartPosition,
            _db, folderIndex,
            &curUnpacked,

            decodeStream,
            lps,
            NULL // *inStreamMainRes
            , dataAfterEnd_Error
            
            Z7_7Z_DECODER_CRYPRO_VARS
            #if !defined(Z7_ST)
              , true, _numThreads, _memUsage_Decompress
            #endif
            );

        #ifndef Z7_NO_CRYPTO
        if (!verifyPassword)
          break;
        
        bool ok = (result == S_OK && !dataAfterEnd_Error);
        if (ok && useMem)
          ok = memStream->GetPos() == curUnpacked
              && CheckFilesCrc(_db, verify_firstFile, verify_numFiles,
                  memBuf, memBuf.Size());
        else if (ok && useDiscard)
        {
          // the CRC of the whole folder is optional in 7z archives; it can be checked only
          // if the whole folder was decoded. The CRCs of the files are checked in the second pass.
          if (_db.FolderCRCs.ValidAndDefined(folderIndex)
              && curUnpacked == _db.GetFolderUnpackSize(folderIndex))
            ok = (discardStream->GetCRC() == _db.FolderCRCs.Vals[folderIndex]);
        }
        
        if (ok)
        {
          // the password is right: put the checked data to the files
          if (useMem)
            result = WriteStream(outStream, memBuf, memBuf.Size());
          else
          {
            dataAfterEnd_Error = false;
            result = decoder.Decode(
                EXTERNAL_CODECS_VARS
                _inStream,
                _db.ArcInfo.DataStartPosition,
                _db, folderIndex,
                &curUnpacked,

                outStream,
                lps,
                NULL // *inStreamMainRes
                , dataAfterEnd_Error
                
                Z7_7Z_DECODER_CRYPRO_VARS
                #if !defined(Z7_ST)
                  , true, _numThreads, _memUsage_Decompress
                #endif
                );
          }
          break;
        }
        
        // the password is wrong: try the next password of the list
        if (isEncrypted && PasswordList_GetNext(getNextPassword))
          continue;
        
        if (result == S_OK) // the data was decoded, but its CRC is wrong
          result = S_FALSE;
        break;
        #endif
        
        #ifdef Z7_NO_CRYPTO
        break;
        #endif
      }

      if (result == S_FALSE || result == E_NOTIMPL || dataAfterEnd_Error)
      {
        const bool wasFinished = folderOutStream->WasWritingFinished();

        int resOp = NExtract::NOperationResult::kDataError;
        
        if (result != S_FALSE)
        {
          if (result == E_NOTIMPL)
            resOp = NExtract::NOperationResult::kUnsupportedMethod;
          else if (wasFinished && dataAfterEnd_Error)
            resOp = NExtract::NOperationResult::kDataAfterEnd;
        }

        RINOK(folderOutStream->FlushCorrupted(resOp))

        if (wasFinished)
        {
          // we don't show error, if it's after required files
          if (/* !folderOutStream->ExtraWriteWasCut && */ callbackMessage)
          {
            RINOK(callbackMessage->ReportExtractResult(NEventIndexType::kBlockIndex, folderIndex, resOp))
          }
        }
        continue;
      }
      
      if (result != S_OK)
        return result;

      #ifndef Z7_NO_CRYPTO
      // by keklick1337 (26.06 port fix) \/
      // An archive without encrypted headers learns the password only here, when
      // its data folder is decoded successfully: report that the password is valid
      // (the console prints it once per archive when -fp is used).
      if (isEncrypted && getNextPassword)
        RINOK(getNextPassword->CryptoPasswordValid())
      // by keklick1337 /\~
      #endif

      RINOK(folderOutStream->FlushCorrupted(NExtract::NOperationResult::kDataError))
      continue;
    }
    catch(...)
    {
      RINOK(folderOutStream->FlushCorrupted(NExtract::NOperationResult::kDataError))
      // continue;
      // return E_FAIL;
      throw;
    }
  }

  return S_OK;

  COM_TRY_END
}

}}

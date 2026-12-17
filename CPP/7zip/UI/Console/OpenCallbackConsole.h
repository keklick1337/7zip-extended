// OpenCallbackConsole.h

#ifndef ZIP7_INC_OPEN_CALLBACK_CONSOLE_H
#define ZIP7_INC_OPEN_CALLBACK_CONSOLE_H

#include "../../../Common/StdOutStream.h"

#include "../Common/ArchiveOpenCallback.h"

#include "PercentPrinter.h"

// by abc321 \/
#ifndef Z7_NO_CRYPTO
// by abc321 /\~

#include "../../../Windows/FileIO.h"
#include "../../../Common/MyBuffer.h"
#include "../../../Common/StringConvert.h"

// by abc321 \/
// Password list file for the -fp{File} switch: one password per line.
// The original version (by abc321) used std::wifstream with a codecvt facet and
// opened the file through a narrowed copy of the name, which works for ASCII names only.
// Rewritten by keklick1337: the file is read as bytes with the 7-Zip file API (Unicode
// names on all systems), every line is decoded as UTF-8 (a UTF-8 BOM and CRLF line
// endings are accepted), empty lines are skipped. Restart() reads the list again from
// the beginning (it is used for every new archive on the command line).
class CPasswordReader
{
private:
	NWindows::NFile::NIO::CInFile File;
	FString FileName;
	bool IsOpened;
	bool FirstLineGot;
	CBuffer<Byte> Buffer;
	size_t BufSize;
	size_t BufPos;

	bool ReadLine(AString &line)
	{
		line.Empty();
		for (;;)
		{
			if (BufPos == BufSize)
			{
				size_t processed = 0;
				if (!File.ReadFull(Buffer, Buffer.Size(), processed))
					return false;
				if (processed == 0)
					return !line.IsEmpty();
				BufSize = processed;
				BufPos = 0;
			}
			const Byte b = Buffer[BufPos++];
			if (b == '\n')
				return true;
			line += (char)b;
		}
	}

public:
	CPasswordReader(CFSTR fileName):
		IsOpened(false),
		FirstLineGot(false),
		BufSize(0),
		BufPos(0)
	{
		Buffer.Alloc(1 << 16);
		FileName = fileName;
		IsOpened = File.Open(fileName);
	}

	~CPasswordReader()
	{
		File.Close();
	}

	bool IsOpen() const { return IsOpened; }

	// by keklick1337: the next archive starts with the first password of the list again
	void Restart()
	{
		File.Close();
		IsOpened = File.Open(FileName);
		FirstLineGot = false;
		BufSize = 0;
		BufPos = 0;
	}

	// S_OK : the next password is in (*Password)
	// S_FALSE : there is no more password (end of the list or the file can't be opened)
	HRESULT GetNextPassword(UString *Password)
	{
		Password->Empty();
		if (!IsOpened)
			return S_FALSE;
		for (;;)
		{
			AString line;
			if (!ReadLine(line))
				return S_FALSE;
			if (!FirstLineGot)
			{
				FirstLineGot = true;
				// UTF-8 byte order mark
				if (line.Len() >= 3 && (Byte)line[0] == 0xEF && (Byte)line[1] == 0xBB && (Byte)line[2] == 0xBF)
					line.Delete(0, 3);
			}
			if (!line.IsEmpty() && line.Back() == '\r')
				line.DeleteFrom(line.Len() - 1);
			if (line.IsEmpty())
				continue;
			*Password = MultiByteToUnicodeString(line, CP_UTF8);
			return S_OK;
		}
	}
};
#endif
// by abc321 /\~

class COpenCallbackConsole: public IOpenCallbackUI
{
protected:
  CPercentPrinter _percent;

  CStdOutStream *_so;
  CStdOutStream *_se;

  // UInt64 _totalFiles;
  UInt64 _totalBytes;
  bool _totalFilesDefined;
  // bool _totalBytesDefined;

  bool NeedPercents() const { return _percent._so && !_percent.DisablePrint; }

public:

  bool MultiArcMode;

  void ClosePercents()
  {
    if (NeedPercents())
      _percent.ClosePrint(true);
  }

  COpenCallbackConsole():
      _totalBytes(0),
      _totalFilesDefined(false),
      // _totalBytesDefined(false),
      MultiArcMode(false)
      
      #ifndef Z7_NO_CRYPTO
      , PasswordIsDefined(false)
      // , PasswordWasAsked(false)
	  , PasswordReader(NULL) // by abc321
	  , PasswordBruteforced(false) // by abc321
	  , PasswordPrinted(false) // by abc321
	  , CmdLinePasswordIsDefined(false) // by keklick1337
      #endif
      
      {}

  virtual ~COpenCallbackConsole() {}
  
  void Init(
      CStdOutStream *outStream,
      CStdOutStream *errorStream,
      CStdOutStream *percentStream,
      bool disablePercents)
  {
    _so = outStream;
    _se = errorStream;
    _percent._so = percentStream;
    _percent.DisablePrint = disablePercents;
  }

  Z7_IFACE_IMP(IOpenCallbackUI)
  
  #ifndef Z7_NO_CRYPTO
  bool PasswordIsDefined;
  // bool PasswordWasAsked;
  UString Password;
  CPasswordReader *PasswordReader; // by abc321
  bool PasswordBruteforced; // by abc321
  bool PasswordPrinted; // by abc321

  // by keklick1337 \/
  // The password given with -p (if any). It is tried first for every archive,
  // the list (-fp) is tried after it.
  bool CmdLinePasswordIsDefined;
  UString CmdLinePassword;

  // Connects the password list and sets the state for a new archive:
  // the list is read from its first line again, the first password to try is
  // the -p password or, without -p, the first line of the list.
  // CmdLinePasswordIsDefined / CmdLinePassword must be set before the call.
  void SetPasswordReader(CPasswordReader *reader)
  {
    PasswordReader = reader;
    if (!reader)
      return;
    reader->Restart();
    PasswordIsDefined = CmdLinePasswordIsDefined;
    Password = CmdLinePassword;
    PasswordBruteforced = false;
    PasswordPrinted = false;
    if (!PasswordIsDefined)
    {
      UString p;
      if (reader->GetNextPassword(&p) == S_OK && !p.IsEmpty())
      {
        Password = p;
        PasswordIsDefined = true;
        PasswordBruteforced = true;
      }
    }
  }
  // by keklick1337 /\~
  #endif
};

#endif

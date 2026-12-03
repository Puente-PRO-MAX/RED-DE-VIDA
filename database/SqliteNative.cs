using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class SqliteNative
{
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    private delegate int RowCallback(IntPtr context, int columnCount, IntPtr values, IntPtr names);

    [DllImport("winsqlite3.dll", EntryPoint = "sqlite3_open16", CallingConvention = CallingConvention.Cdecl, CharSet = CharSet.Unicode)]
    private static extern int OpenDatabase(string filename, out IntPtr database);

    [DllImport("winsqlite3.dll", EntryPoint = "sqlite3_exec", CallingConvention = CallingConvention.Cdecl)]
    private static extern int RunSql(IntPtr database, byte[] sql, RowCallback callback, IntPtr context, out IntPtr errorMessage);

    [DllImport("winsqlite3.dll", EntryPoint = "sqlite3_errmsg16", CallingConvention = CallingConvention.Cdecl)]
    private static extern IntPtr GetErrorMessage(IntPtr database);

    [DllImport("winsqlite3.dll", EntryPoint = "sqlite3_free", CallingConvention = CallingConvention.Cdecl)]
    private static extern void Free(IntPtr memory);

    [DllImport("winsqlite3.dll", EntryPoint = "sqlite3_close", CallingConvention = CallingConvention.Cdecl)]
    private static extern int CloseDatabase(IntPtr database);

    public static void Execute(string filename, string sql)
    {
        IntPtr database = Open(filename);
        try
        {
            IntPtr errorMessage;
            int result = RunSql(database, ToUtf8(sql), null, IntPtr.Zero, out errorMessage);
            ThrowIfError(database, result, errorMessage);
        }
        finally
        {
            Close(database);
        }
    }

    public static string[][] Query(string filename, string sql)
    {
        IntPtr database = Open(filename);
        var rows = new List<string[]>();
        RowCallback callback = delegate(IntPtr context, int columnCount, IntPtr values, IntPtr names)
        {
            var valuePointers = new IntPtr[columnCount];
            Marshal.Copy(values, valuePointers, 0, columnCount);
            var row = new string[columnCount];
            for (int index = 0; index < columnCount; index++)
            {
                row[index] = valuePointers[index] == IntPtr.Zero
                    ? null
                    : PtrToUtf8String(valuePointers[index]);
            }
            rows.Add(row);
            return 0;
        };

        try
        {
            IntPtr errorMessage;
            int result = RunSql(database, ToUtf8(sql), callback, IntPtr.Zero, out errorMessage);
            GC.KeepAlive(callback);
            ThrowIfError(database, result, errorMessage);
            return rows.ToArray();
        }
        finally
        {
            Close(database);
        }
    }

    private static IntPtr Open(string filename)
    {
        IntPtr database;
        int result = OpenDatabase(filename, out database);
        if (result != 0)
        {
            string message = database == IntPtr.Zero
                ? "No se pudo abrir la base SQLite."
                : Marshal.PtrToStringUni(GetErrorMessage(database));
            if (database != IntPtr.Zero)
            {
                Close(database);
            }
            throw new InvalidOperationException(message);
        }
        return database;
    }

    private static byte[] ToUtf8(string value)
    {
        byte[] text = Encoding.UTF8.GetBytes(value);
        Array.Resize(ref text, text.Length + 1);
        return text;
    }

    private static string PtrToUtf8String(IntPtr value)
    {
        var bytes = new List<byte>();
        int offset = 0;
        byte current;
        while ((current = Marshal.ReadByte(value, offset++)) != 0)
        {
            bytes.Add(current);
        }
        return Encoding.UTF8.GetString(bytes.ToArray());
    }

    private static void ThrowIfError(IntPtr database, int result, IntPtr errorMessage)
    {
        if (result == 0)
        {
            return;
        }

        string message = errorMessage == IntPtr.Zero
            ? Marshal.PtrToStringUni(GetErrorMessage(database))
            : Marshal.PtrToStringAnsi(errorMessage);
        if (errorMessage != IntPtr.Zero)
        {
            Free(errorMessage);
        }
        throw new InvalidOperationException(message);
    }

    private static void Close(IntPtr database)
    {
        if (database != IntPtr.Zero && CloseDatabase(database) != 0)
        {
            throw new InvalidOperationException("No se pudo cerrar la conexión SQLite.");
        }
    }
}

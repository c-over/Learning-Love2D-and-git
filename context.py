import os

# 设置你的游戏项目路径
PROJECT_PATH = r"D:\92507\Documents\LOVE programs\firstgame rebuild2" 
# 设置输出文件
OUTPUT_FILE = "Project_Code_Dump.txt"

# 不需要读取的文件类型或目录
EXCLUDE_DIRS = {'.git', '.vscode', 'love', 'build'}
INCLUDE_EXTS = {'.lua', '.txt', '.md'}

def merge_files():
    with open(OUTPUT_FILE, 'w', encoding='utf-8') as outfile:
        outfile.write(f"=== PROJECT ROOT: {PROJECT_PATH} ===\n\n")
        
        for root, dirs, files in os.walk(PROJECT_PATH):
            # 过滤文件夹
            dirs[:] = [d for d in dirs if d not in EXCLUDE_DIRS]
            
            for file in files:
                ext = os.path.splitext(file)[1]
                if ext in INCLUDE_EXTS:
                    file_path = os.path.join(root, file)
                    rel_path = os.path.relpath(file_path, PROJECT_PATH)
                    
                    try:
                        with open(file_path, 'r', encoding='utf-8') as infile:
                            content = infile.read()
                            
                        # 写入文件头标记，这对AI识别非常重要
                        outfile.write(f"\n\n{'='*20}\n")
                        outfile.write(f"FILE START: {rel_path}\n")
                        outfile.write(f"{'='*20}\n")
                        outfile.write(content)
                        outfile.write(f"\n\n--- FILE END: {rel_path} ---\n")
                        print(f"Added: {rel_path}")
                        
                    except Exception as e:
                        print(f"Error reading {file}: {e}")

if __name__ == '__main__':
    merge_files()
    print("Done! Check " + OUTPUT_FILE)
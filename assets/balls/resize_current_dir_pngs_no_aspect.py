import os
from PIL import Image
import tkinter as tk
from tkinter import simpledialog, messagebox

def resize_images():
    # Get width and height from user input
    root = tk.Tk()
    root.withdraw()  # Hide the main window
    
    try:
        width = simpledialog.askinteger("Resize Images", "Enter width in pixels:", 
                                      minvalue=1, maxvalue=10000)
        if width is None:  # User clicked cancel
            return
            
        height = simpledialog.askinteger("Resize Images", "Enter height in pixels:", 
                                       minvalue=1, maxvalue=10000)
        if height is None:  # User clicked cancel
            return
    except:
        messagebox.showerror("Error", "Please enter valid numbers for width and height")
        return

    processed_count = 0
    
    for root_dir, _, files in os.walk('.'):
        for filename in files:
            if filename.lower().endswith('.png'):
                filepath = os.path.join(root_dir, filename)
                try:
                    with Image.open(filepath) as img:
                        if img.mode != 'RGBA':
                            img = img.convert('RGBA')
                        
                        # Resize the image
                        resized_img = img.resize((width, height), Image.LANCZOS)
                        
                        # Overwrite the original file
                        resized_img.save(filepath)
                        processed_count += 1
                except Exception as e:
                    print(f"Error processing {filename}: {e}")
    
    # Show results popup
    messagebox.showinfo("Processing Complete", 
                      f"Successfully resized {processed_count} PNG images to {width}x{height} pixels.")
    root.destroy()

if __name__ == '__main__':
    resize_images()